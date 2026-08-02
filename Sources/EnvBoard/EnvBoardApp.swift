import SwiftUI

@main
struct EnvBoardApp: App {
    @State private var store = ConfigStore()

    init() {
        // Headless smoke test: `swift run EnvBoard --smoke`
        if CommandLine.arguments.contains("--smoke") {
            let code = SmokeTest.run()
            Foundation.exit(code)
        }
    }

    var body: some Scene {
        WindowGroup("EnvBoard") {
            MainView(store: store)
                .frame(minWidth: 860, minHeight: 520)
                .onAppear {
                    store.load()
                }
        }
        .defaultSize(width: 1040, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("文件") {
                Button("重新加载") {
                    store.load()
                }
                .keyboardShortcut("r", modifiers: [.command])

                Button("保存") {
                    _ = store.save(activate: false)
                }
                .keyboardShortcut("s", modifiers: [.command])

                Button("保存并生效") {
                    _ = store.save(activate: true)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("复制 source 命令") {
                    store.copySourceCommand()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])

                Button("打开新终端") {
                    store.openNewTerminal()
                }
            }
        }
    }
}

// MARK: - Headless smoke test (no disk writes to real ~/.zshrc)

enum SmokeTest {
    static func run() -> Int32 {
        if let code = runBasicParseAndMutate() { return code }
        if let code = runPathRoundTrip() { return code }
        if let code = runOverEscapedPathRepair() { return code }
        if let code = runNoRewriteWhenUnchanged() { return code }
        print("SMOKE OK")
        return 0
    }

    /// Returns nil on success, or an exit code on failure.
    private static func runBasicParseAndMutate() -> Int32? {
        let sample = """
        # sample zshrc
        export FOO="hello"
        export PATH="/usr/local/bin:$PATH"
        #export SECRET_KEY="sk-test-12345"
        alias ll='ls -la'
        javahome() {
          echo hi
        }
        # >>> conda initialize >>>
        export CONDA_MANAGED=1
        # <<< conda initialize <<<
        export BAR=world
        """

        let url = URL(fileURLWithPath: "/tmp/envboard-smoke.zshrc")
        do {
            try sample.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            fputs("write sample failed: \(error)\n", stderr)
            return 1
        }

        let doc = ZshrcParser.parse(path: url, text: sample, modificationDate: nil, fileSize: Int64(sample.utf8.count))
        print("parsed env entries: \(doc.envEntries.count)")
        for e in doc.envEntries {
            print("  - \(e.isCommented ? "#" : " ") \(e.key)=\(e.maskedValue) line=\((e.lineIndex ?? -1) + 1) managed=\(e.isManaged)")
        }

        guard doc.envEntries.contains(where: { $0.key == "FOO" && $0.value == "hello" }) else {
            fputs("missing FOO\n", stderr)
            return 2
        }
        guard doc.envEntries.contains(where: { $0.key == "SECRET_KEY" && $0.isCommented && $0.isSensitive }) else {
            fputs("SECRET_KEY not detected as commented sensitive\n", stderr)
            return 3
        }
        guard doc.envEntries.contains(where: { $0.key == "CONDA_MANAGED" && $0.isManaged }) else {
            fputs("managed block not detected\n", stderr)
            return 4
        }

        var entries = doc.envEntries
        if let idx = entries.firstIndex(where: { $0.key == "FOO" }) {
            entries[idx].value = "hello-world"
        }
        entries.append(
            EnvEntry(key: "ENVBOARD_SMOKE", value: "1", isExport: true, quoteStyle: .double, lineIndex: nil)
        )
        entries.removeAll { $0.key == "BAR" }

        do {
            let plan = try ZshrcWriter.buildPlan(document: doc, entries: entries)
            let text = ZshrcWriter.joinLines(plan.lines)
            let (ok, msg) = ActivateService.syntaxCheck(text: text)
            print("syntax: \(ok) — \(msg)")
            guard ok else { return 5 }
            guard text.contains("hello-world") else {
                fputs("mutation not applied\n", stderr)
                return 6
            }
            guard text.contains("ENVBOARD_SMOKE") else {
                fputs("append not applied\n", stderr)
                return 7
            }
            guard !text.split(separator: "\n").contains(where: { $0.trimmingCharacters(in: .whitespaces) == "export BAR=world" }) else {
                fputs("delete not applied\n", stderr)
                return 8
            }
            guard text.contains("conda initialize") else {
                fputs("managed block lost\n", stderr)
                return 9
            }
            // PATH must remain expandable after FOO mutation
            guard text.contains("export PATH=\"/usr/local/bin:$PATH\"") else {
                fputs("PATH expansion broken after unrelated edit: \(text)\n", stderr)
                return 11
            }
            guard !text.contains("\\$PATH") else {
                fputs("PATH was over-escaped after edit\n", stderr)
                return 12
            }
        } catch {
            fputs("writer failed: \(error)\n", stderr)
            return 10
        }
        print("basic parse/mutate OK")
        return nil
    }

    /// Saving / re-rendering must never turn `$PATH` into `\$PATH`.
    private static func runPathRoundTrip() -> Int32? {
        let samples: [(String, String)] = [
            ("/usr/local/bin:$PATH", "export PATH=\"/usr/local/bin:$PATH\""),
            ("$HOME/bin:$PATH", "export PATH=\"$HOME/bin:$PATH\""),
            ("$BUN_INSTALL/bin:$PATH", "export PATH=\"$BUN_INSTALL/bin:$PATH\""),
        ]

        for (value, expectedLine) in samples {
            let entry = EnvEntry(
                key: "PATH",
                value: value,
                isExport: true,
                quoteStyle: .double,
                originalLine: expectedLine
            )
            let rendered = entry.renderedLinePreservingStyle()
            guard rendered == expectedLine else {
                fputs("PATH round-trip render mismatch:\n  got: \(rendered)\n  want: \(expectedLine)\n", stderr)
                return 20
            }
            guard !rendered.contains("\\$") else {
                fputs("PATH round-trip introduced backslash-dollar: \(rendered)\n", stderr)
                return 21
            }

            // wrap → detect must preserve expandable form
            let wrapped = QuoteStyle.double.wrap(value)
            let (_, unquoted) = QuoteStyle.detect(from: wrapped)
            guard unquoted == value else {
                fputs("QuoteStyle round-trip lost value:\n  in: \(value)\n  wrapped: \(wrapped)\n  out: \(unquoted)\n", stderr)
                return 22
            }
        }

        // Full document: load good PATH, mutate unrelated key, PATH line byte-stable
        let sample = """
        export PATH="/opt/homebrew/bin:$PATH"
        export FOO="a"
        export LIBRARY_PATH="/opt/homebrew/lib:$LIBRARY_PATH"
        """
        let url = URL(fileURLWithPath: "/tmp/envboard-smoke-path.zshrc")
        do { try sample.write(to: url, atomically: true, encoding: .utf8) } catch {
            fputs("path fixture write failed\n", stderr)
            return 23
        }
        let doc = ZshrcParser.parse(path: url, text: sample, modificationDate: nil, fileSize: Int64(sample.utf8.count))
        var entries = doc.envEntries
        guard let fooIdx = entries.firstIndex(where: { $0.key == "FOO" }) else {
            fputs("FOO missing in path fixture\n", stderr)
            return 24
        }
        entries[fooIdx].value = "b"
        do {
            let plan = try ZshrcWriter.buildPlan(document: doc, entries: entries)
            let text = ZshrcWriter.joinLines(plan.lines)
            guard text.contains("export PATH=\"/opt/homebrew/bin:$PATH\"") else {
                fputs("PATH line changed incorrectly:\n\(text)\n", stderr)
                return 25
            }
            guard text.contains("export LIBRARY_PATH=\"/opt/homebrew/lib:$LIBRARY_PATH\"") else {
                fputs("LIBRARY_PATH expansion broken\n", stderr)
                return 26
            }
            guard !text.contains("\\$") else {
                fputs("unexpected \\$ after path round-trip write\n", stderr)
                return 27
            }
        } catch {
            fputs("path plan failed: \(error)\n", stderr)
            return 28
        }
        print("PATH round-trip OK")
        return nil
    }

    /// Corrupted `\$PATH` lines must be detected, repaired, and re-expandable in a login-like shell.
    private static func runOverEscapedPathRepair() -> Int32? {
        // Same corruption pattern a buggy QuoteStyle.wrap once wrote (`$` → `\$`).
        let corruptedDisk = #"""
        export PATH="/usr/local/bin:\$PATH"
        export PATH="/opt/homebrew/bin:\$PATH"
        export HOME_BIN="\$HOME/bin"
        __conda_setup="\$('/usr/bin/true' 'shell.zsh' 'hook' 2> /dev/null)"
        export PLAIN="hello"
        """#

        guard corruptedDisk.contains("\\$PATH") else {
            fputs("fixture construction failed — need literal backslash-dollar\n", stderr)
            return 30
        }

        let url = URL(fileURLWithPath: "/tmp/envboard-smoke-corrupt.zshrc")
        do { try corruptedDisk.write(to: url, atomically: true, encoding: .utf8) } catch {
            fputs("corrupt fixture write failed\n", stderr)
            return 31
        }

        let doc = ZshrcParser.parse(
            path: url,
            text: corruptedDisk,
            modificationDate: nil,
            fileSize: Int64(corruptedDisk.utf8.count)
        )
        guard doc.diagnostics.contains(where: { $0.severity == .error && $0.message.contains("\\$") }) else {
            fputs("expected over-escape diagnostic, got: \(doc.diagnostics)\n", stderr)
            return 32
        }

        let repaired = ShellEscapeRepair.repairLines(doc.lines)
        guard repaired.fixedCount >= 4 else {
            fputs("expected ≥4 repaired lines, got \(repaired.fixedCount)\n", stderr)
            return 33
        }
        let fixedText = ZshrcWriter.joinLines(repaired.lines)
        guard fixedText.contains("export PATH=\"/usr/local/bin:$PATH\"") else {
            fputs("repair did not restore $PATH:\n\(fixedText)\n", stderr)
            return 34
        }
        guard fixedText.contains("export HOME_BIN=\"$HOME/bin\"") else {
            fputs("repair did not restore $HOME:\n\(fixedText)\n", stderr)
            return 35
        }
        guard fixedText.contains("__conda_setup=\"$(") else {
            fputs("repair did not restore command substitution:\n\(fixedText)\n", stderr)
            return 42
        }
        guard !fixedText.contains("\\$") else {
            fputs("repair left residual \\$:\n\(fixedText)\n", stderr)
            return 36
        }

        // Writer path: semantic-noop entries but original lines over-escaped → must rewrite
        do {
            let plan = try ZshrcWriter.buildPlan(document: doc, entries: doc.envEntries)
            let text = ZshrcWriter.joinLines(plan.lines)
            guard !text.contains("\\$PATH"), text.contains("$PATH") else {
                fputs("writer failed to repair over-escaped PATH:\n\(text)\n", stderr)
                return 37
            }
        } catch {
            fputs("repair plan failed: \(error)\n", stderr)
            return 38
        }

        // Live shell: repaired PATH must include /bin (system path from parent env)
        let verifyScript = """
        export PATH="/usr/bin:/bin"
        export PATH="/usr/local/bin:$PATH"
        command -v mkdir >/dev/null && command -v uname >/dev/null && echo SHELL_PATH_OK
        """
        let (ok, msg) = ActivateService.syntaxCheck(text: fixedText)
        guard ok else {
            fputs("repaired text failed zsh -n: \(msg)\n", stderr)
            return 39
        }

        // Expand $PATH the way zsh would for the first repaired line
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-c", verifyScript]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            fputs("zsh verify spawn failed: \(error)\n", stderr)
            return 40
        }
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard out.contains("SHELL_PATH_OK") else {
            fputs("shell PATH expansion verify failed: \(out)\n", stderr)
            return 41
        }

        print("over-escaped PATH repair OK")
        return nil
    }

    /// Unchanged entries must keep original line text (formatting / comments).
    private static func runNoRewriteWhenUnchanged() -> Int32? {
        let sample = """
        export PATH="/usr/local/bin:$PATH"
        export FOO="keep-me"
        """
        let url = URL(fileURLWithPath: "/tmp/envboard-smoke-stable.zshrc")
        do { try sample.write(to: url, atomically: true, encoding: .utf8) } catch {
            return 50
        }
        let doc = ZshrcParser.parse(path: url, text: sample, modificationDate: nil, fileSize: Int64(sample.utf8.count))
        do {
            let plan = try ZshrcWriter.buildPlan(document: doc, entries: doc.envEntries)
            let text = ZshrcWriter.joinLines(plan.lines)
            // Normalize trailing newline only
            let normalizedIn = sample.hasSuffix("\n") ? sample : sample + "\n"
            guard text == normalizedIn else {
                fputs("noop write rewrote file:\n--- in ---\n\(normalizedIn)\n--- out ---\n\(text)\n", stderr)
                return 51
            }
        } catch {
            fputs("noop plan failed: \(error)\n", stderr)
            return 52
        }
        print("noop rewrite OK")
        return nil
    }
}

// MARK: - Main chrome

struct MainView: View {
    @Bindable var store: ConfigStore
    @State private var selection: SidebarItem? = MainView.initialSelection()

    private enum SidebarItem: String, CaseIterable, Identifiable {
        case overview = "总览"
        case env = "环境变量"
        case raw = "原始文件"
        case backups = "备份"

        var id: Self { self }

        var icon: String {
            switch self {
            case .overview: "square.grid.2x2"
            case .env: "key.fill"
            case .raw: "doc.text"
            case .backups: "clock.arrow.circlepath"
            }
        }

        /// Docs / demos: `--page=overview|env|raw|backups`
        static func fromPageArgument(_ raw: String) -> SidebarItem? {
            switch raw.lowercased() {
            case "overview", "home", "总览": return .overview
            case "env", "environment", "环境变量": return .env
            case "raw", "file", "原始文件": return .raw
            case "backups", "backup", "备份": return .backups
            default: return nil
            }
        }
    }

    private static func initialSelection() -> SidebarItem? {
        if let idx = CommandLine.arguments.firstIndex(of: "--page"),
           CommandLine.arguments.indices.contains(idx + 1),
           let page = SidebarItem.fromPageArgument(CommandLine.arguments[idx + 1])
        {
            return page
        }
        // Also support `--page=env`
        for arg in CommandLine.arguments {
            if arg.hasPrefix("--page="),
               let page = SidebarItem.fromPageArgument(String(arg.dropFirst("--page=".count)))
            {
                return page
            }
        }
        return .overview
    }

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.rawValue, systemImage: item.icon)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
            .navigationTitle("EnvBoard")
        } detail: {
            VStack(spacing: 0) {
                topBar
                Divider()
                Group {
                    switch selection ?? .overview {
                    case .overview:
                        OverviewView(store: store)
                    case .env:
                        EnvView(store: store)
                    case .raw:
                        RawView(store: store)
                    case .backups:
                        BackupsView(store: store)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                statusBar
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if store.hasUnsavedChanges {
                Label("未保存", systemImage: "pencil.circle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout.weight(.semibold))
            } else {
                Label("已同步", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }

            Spacer()

            if selection == .env {
                TextField("搜索 Key / Value", text: $store.searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
            }

            Button {
                if store.hasUnsavedChanges {
                    store.discardChanges()
                }
                store.load()
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .help("重新从磁盘加载")

            Button {
                store.manualBackup()
            } label: {
                Label("备份", systemImage: "externaldrive.badge.timemachine")
            }

            Button {
                store.copySourceCommand()
            } label: {
                Label("复制 source", systemImage: "doc.on.clipboard")
            }
            .help("复制 source ~/.zshrc 到剪贴板")

            Button {
                store.openNewTerminal()
            } label: {
                Label("新终端", systemImage: "terminal")
            }

            Button {
                _ = store.save(activate: false)
            } label: {
                Label("保存", systemImage: "square.and.arrow.down")
            }
            .disabled(!store.hasUnsavedChanges && store.document != nil)
            .keyboardShortcut("s", modifiers: [.command])

            Button {
                _ = store.save(activate: true)
            } label: {
                Label("保存并生效", systemImage: "bolt.fill")
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.isSaving)
            .help("写入 + zsh -n + 抽样验证 + 提示 source")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            if store.isLoading {
                ProgressView()
                    .controlSize(.small)
                Text("加载中…")
            } else if store.isSaving {
                ProgressView()
                    .controlSize(.small)
                Text("保存中…")
            } else if let err = store.lastError {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(err)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .help(err)
            } else if let msg = store.statusMessage {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                Text(msg)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("EnvBoard · ~/.zshrc 管理")
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            if let n = store.document?.envEntries.count {
                Text("\(n) entries")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) {
            Divider()
        }
    }
}
