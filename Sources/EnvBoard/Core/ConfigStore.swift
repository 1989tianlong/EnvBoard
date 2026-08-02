import Foundation
import Observation

/// Central app state: load / edit / save / backup / activate `~/.zshrc`.
@Observable
@MainActor
final class ConfigStore {
    var document: ZshrcDocument?
    var workingEntries: [EnvEntry] = []
    var isLoading = false
    var isSaving = false
    var lastError: String?
    var lastActivation: ActivationResult?
    var statusMessage: String?
    var searchText: String = ""
    var showSensitiveValues = false
    var hasUnsavedChanges = false

    /// Snapshot of mtime when we loaded/saved — used for external modification detection.
    private var loadedModificationDate: Date?
    private var loadedRawText: String = ""

    let backupService = BackupService()
    var backups: [BackupRecord] = []

    var zshrcURL: URL {
        // Override for demos / docs / tests: ENVBOARD_ZSHRC_PATH=/path/to/file
        if let override = ProcessInfo.processInfo.environment["ENVBOARD_ZSHRC_PATH"],
           !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".zshrc")
    }

    var filteredEntries: [EnvEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return workingEntries }
        return workingEntries.filter {
            $0.key.localizedCaseInsensitiveContains(q)
                || $0.value.localizedCaseInsensitiveContains(q)
        }
    }

    // MARK: - Load

    func load(from url: URL? = nil) {
        isLoading = true
        lastError = nil
        lastActivation = nil
        defer { isLoading = false }

        let target = url ?? zshrcURL
        let fm = FileManager.default

        guard fm.fileExists(atPath: target.path) else {
            // Create empty document if missing
            let empty = ZshrcDocument(
                path: target,
                rawText: "",
                lines: [""],
                envEntries: [],
                modificationDate: nil,
                fileSize: 0,
                diagnostics: [
                    DocumentDiagnostic(severity: .info, message: "文件不存在，保存时将创建 \(target.path)"),
                ]
            )
            document = empty
            workingEntries = []
            loadedRawText = ""
            loadedModificationDate = nil
            hasUnsavedChanges = false
            statusMessage = "未找到 .zshrc，可直接新增环境变量"
            refreshBackups()
            return
        }

        do {
            let data = try Data(contentsOf: target)
            guard let text = String(data: data, encoding: .utf8) else {
                throw EnvBoardError.unreadable(target.path)
            }
            let attrs = try fm.attributesOfItem(atPath: target.path)
            let mtime = attrs[.modificationDate] as? Date
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? Int64(data.count)

            var doc = ZshrcParser.parse(
                path: target,
                text: text,
                modificationDate: mtime,
                fileSize: size
            )

            // In-memory repair of over-escaped `$VAR` (e.g. `\$PATH`) so the UI and
            // next save restore expandable shell references. Disk is untouched until save.
            let repaired = ShellEscapeRepair.repairLines(doc.lines)
            var pendingRepairSave = false
            if repaired.fixedCount > 0 {
                let fixedText = ZshrcWriter.joinLines(repaired.lines)
                doc = ZshrcParser.parse(
                    path: target,
                    text: fixedText,
                    modificationDate: mtime,
                    fileSize: Int64(fixedText.utf8.count)
                )
                // Keep loadedRawText as the *disk* content so external-mod checks stay valid;
                // mark dirty so the user (or smoke path) can persist the repair.
                pendingRepairSave = true
            }

            document = doc
            // Repair entry values too (parse may still surface `\$` if line repair missed edge cases)
            workingEntries = doc.envEntries.map { e in
                var copy = e
                if ShellEscapeRepair.valueLooksOverEscaped(copy.value) {
                    copy.value = ShellEscapeRepair.repairValue(copy.value)
                }
                return copy
            }
            loadedRawText = text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            loadedModificationDate = mtime
            hasUnsavedChanges = pendingRepairSave
            if pendingRepairSave {
                statusMessage =
                    "已加载 \(doc.envEntries.count) 个条目；已自动修复 \(repaired.fixedCount) 处 \\$ 转义，请保存写回磁盘"
            } else {
                statusMessage = "已加载 \(doc.envEntries.count) 个环境变量条目"
            }
            refreshBackups()
        } catch {
            lastError = error.localizedDescription
            statusMessage = nil
        }
    }

    func refreshBackups() {
        backups = backupService.listBackups()
    }

    // MARK: - Mutations

    func updateEntry(_ entry: EnvEntry) {
        guard let idx = workingEntries.firstIndex(where: { $0.id == entry.id }) else { return }
        var next = entry
        next.isSensitive = EnvEntry.looksSensitive(key: next.key, value: next.value)
        workingEntries[idx] = next
        hasUnsavedChanges = true
        statusMessage = "已修改 \(next.key)（未保存）"
    }

    func toggleCommented(_ entry: EnvEntry) {
        var e = entry
        e.isCommented.toggle()
        updateEntry(e)
    }

    func deleteEntry(_ entry: EnvEntry) {
        workingEntries.removeAll { $0.id == entry.id }
        hasUnsavedChanges = true
        statusMessage = "已删除 \(entry.key)（未保存）"
    }

    func addEntry(key: String, value: String, isExport: Bool = true) throws {
        try ZshrcWriter.validateKey(key)
        var style: QuoteStyle = .double
        if !ZshrcWriter.needsQuoting(value), !value.isEmpty {
            // Prefer double for safety on empty already handled
            style = value.contains(" ") ? .double : .double
        }
        let entry = EnvEntry(
            key: key,
            value: value,
            isExport: isExport,
            isCommented: false,
            quoteStyle: style,
            lineIndex: nil,
            originalLine: "",
            isSensitive: EnvEntry.looksSensitive(key: key, value: value),
            isManaged: false,
            indent: ""
        )
        workingEntries.append(entry)
        hasUnsavedChanges = true
        statusMessage = "已新增 \(key)（未保存）"
    }

    // MARK: - Save

    @discardableResult
    func save(activate: Bool = false, verifyKeys keys: [String] = []) -> Bool {
        guard let doc = document else {
            lastError = "没有可保存的文档"
            return false
        }
        isSaving = true
        lastError = nil
        defer { isSaving = false }

        do {
            try assertNotExternallyModified(doc: doc)

            let plan = try ZshrcWriter.buildPlan(document: doc, entries: workingEntries)
            let newText = ZshrcWriter.joinLines(plan.lines)

            let (ok, msg) = ActivateService.syntaxCheck(text: newText)
            guard ok else {
                throw EnvBoardError.syntaxCheckFailed(msg)
            }

            // Backup before write if file exists
            let fm = FileManager.default
            if fm.fileExists(atPath: doc.path.path) {
                _ = try backupService.backup(fileAt: doc.path, reason: "pre-save")
            }

            try atomicWrite(newText, to: doc.path)

            // Reload from disk for fresh indices
            load(from: doc.path)
            statusMessage = "已保存到 \(doc.path.path)"

            if activate {
                let keysToCheck = keys.isEmpty
                    ? workingEntries.filter { !$0.isCommented }.prefix(8).map(\.key)
                    : keys
                // Use post-load document path
                let path = document?.path ?? doc.path
                let text = document?.rawText ?? newText
                lastActivation = ActivateService.buildActivationResult(
                    savedText: text,
                    path: path,
                    keysToVerify: Array(keysToCheck)
                )
                statusMessage = "已保存并完成生效检查"
            }

            refreshBackups()
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func manualBackup() {
        guard let doc = document else { return }
        do {
            if FileManager.default.fileExists(atPath: doc.path.path) {
                _ = try backupService.backup(fileAt: doc.path, reason: "manual")
                refreshBackups()
                statusMessage = "已创建手动备份"
            } else {
                lastError = "文件尚不存在，无法备份"
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func restoreBackup(_ record: BackupRecord) {
        guard let doc = document else { return }
        do {
            try backupService.restore(backup: record, onto: doc.path)
            load(from: doc.path)
            statusMessage = "已从备份恢复"
            lastActivation = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func discardChanges() {
        guard let doc = document else { return }
        workingEntries = doc.envEntries
        hasUnsavedChanges = false
        statusMessage = "已放弃未保存修改"
        lastError = nil
    }

    func copySourceCommand() {
        guard let doc = document else { return }
        ActivateService.copySourceCommand(for: doc.path)
        statusMessage = "已复制：\(ActivateService.sourceCommand(for: doc.path))"
    }

    func openNewTerminal() {
        ActivateService.openNewTerminal()
        statusMessage = "已请求打开新的 Terminal 窗口"
    }

    // MARK: - Helpers

    private func assertNotExternallyModified(doc: ZshrcDocument) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: doc.path.path) else { return }
        let attrs = try fm.attributesOfItem(atPath: doc.path.path)
        let mtime = attrs[.modificationDate] as? Date
        if let loaded = loadedModificationDate, let mtime, abs(mtime.timeIntervalSince(loaded)) > 0.5 {
            // Also compare content quickly
            if let disk = try? String(contentsOf: doc.path, encoding: .utf8) {
                let normalized = disk.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                if normalized != loadedRawText {
                    throw EnvBoardError.externalModification
                }
            }
        }
    }

    private func atomicWrite(_ text: String, to url: URL) throws {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        let tmp = dir.appendingPathComponent(".envboard-\(UUID().uuidString).tmp")
        do {
            try text.write(to: tmp, atomically: true, encoding: .utf8)
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: url)
            }
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        } catch {
            try? fm.removeItem(at: tmp)
            throw EnvBoardError.writeFailed(error.localizedDescription)
        }
    }
}
