import SwiftUI

struct EnvView: View {
    @Bindable var store: ConfigStore

    @State private var showingAdd = false
    @State private var editTarget: EnvEntry?
    @State private var newKey = ""
    @State private var newValue = ""
    @State private var confirmDelete: EnvEntry?

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if store.filteredEntries.isEmpty {
                ContentUnavailableView(
                    store.searchText.isEmpty ? "暂无环境变量" : "无匹配结果",
                    systemImage: "key.slash",
                    description: Text(store.searchText.isEmpty ? "点击右上角新增" : "试试其他关键词")
                )
            } else {
                table
            }
        }
        .sheet(isPresented: $showingAdd) {
            addSheet
        }
        .sheet(item: $editTarget) { entry in
            EditEnvSheet(entry: entry) { updated in
                store.updateEntry(updated)
                editTarget = nil
            } onCancel: {
                editTarget = nil
            }
        }
        .confirmationDialog(
            "删除环境变量？",
            isPresented: Binding(
                get: { confirmDelete != nil },
                set: { if !$0 { confirmDelete = nil } }
            ),
            presenting: confirmDelete
        ) { entry in
            Button("删除 \(entry.key)", role: .destructive) {
                store.deleteEntry(entry)
                confirmDelete = nil
            }
            Button("取消", role: .cancel) { confirmDelete = nil }
        } message: { entry in
            Text("将从工作副本移除 \(entry.key)。保存后才会写入磁盘。")
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Text("环境变量")
                .font(.title2.bold())
            Spacer()
            Toggle("显示密钥", isOn: $store.showSensitiveValues)
                .toggleStyle(.checkbox)
                .help("默认对 API Key 等敏感值脱敏")
            Button {
                newKey = ""
                newValue = ""
                showingAdd = true
            } label: {
                Label("新增", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var table: some View {
        Table(store.filteredEntries) {
            TableColumn("状态") { entry in
                HStack(spacing: 4) {
                    if entry.isCommented {
                        Image(systemName: "eye.slash")
                            .foregroundStyle(.secondary)
                            .help("已注释禁用")
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .help("启用")
                    }
                    if entry.isManaged {
                        Image(systemName: "lock.doc")
                            .foregroundStyle(.orange)
                            .help("位于托管区块，谨慎修改")
                    }
                    if entry.isSensitive {
                        Image(systemName: "key.fill")
                            .foregroundStyle(.pink)
                            .help("敏感")
                    }
                }
            }
            .width(min: 56, ideal: 64, max: 72)

            TableColumn("Key") { entry in
                Text(entry.key)
                    .font(.body.monospaced())
                    .strikethrough(entry.isCommented)
                    .foregroundStyle(entry.isCommented ? .secondary : .primary)
            }
            .width(min: 120, ideal: 180)

            TableColumn("Value") { entry in
                Text(displayValue(entry))
                    .font(.body.monospaced())
                    .foregroundStyle(entry.isCommented ? .secondary : .primary)
                    .lineLimit(1)
                    .help(store.showSensitiveValues || !entry.isSensitive ? entry.value : "已脱敏，打开「显示密钥」查看")
            }
            .width(min: 160, ideal: 320)

            TableColumn("行") { entry in
                Text(entry.lineIndex.map { "\($0 + 1)" } ?? "新")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .width(44)

            TableColumn("操作") { entry in
                HStack(spacing: 6) {
                    Button(entry.isCommented ? "启用" : "禁用") {
                        store.toggleCommented(entry)
                    }
                    .buttonStyle(.borderless)
                    Button("编辑") {
                        editTarget = entry
                    }
                    .buttonStyle(.borderless)
                    Button("删除", role: .destructive) {
                        confirmDelete = entry
                    }
                    .buttonStyle(.borderless)
                }
            }
            .width(min: 160, ideal: 180)
        }
    }

    private func displayValue(_ entry: EnvEntry) -> String {
        if entry.isSensitive && !store.showSensitiveValues {
            return entry.maskedValue
        }
        return entry.value
    }

    private var addSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("新增环境变量")
                .font(.title2.bold())
            TextField("KEY", text: $newKey)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
            TextField("VALUE", text: $newValue)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
            Text("将追加到 ~/.zshrc 末尾，保存时写入。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消") { showingAdd = false }
                    .keyboardShortcut(.cancelAction)
                Button("添加") {
                    do {
                        try store.addEntry(key: newKey.trimmingCharacters(in: .whitespaces), value: newValue)
                        showingAdd = false
                    } catch {
                        store.lastError = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

// MARK: - Edit sheet

private struct EditEnvSheet: View {
    @State private var draft: EnvEntry
    var onSave: (EnvEntry) -> Void
    var onCancel: () -> Void

    init(entry: EnvEntry, onSave: @escaping (EnvEntry) -> Void, onCancel: @escaping () -> Void) {
        _draft = State(initialValue: entry)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("编辑 \(draft.key)")
                .font(.title2.bold())
            LabeledContent("Key") {
                TextField("KEY", text: $draft.key)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .frame(maxWidth: 280)
            }
            LabeledContent("Value") {
                TextField("VALUE", text: $draft.value)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .frame(maxWidth: 360)
            }
            Toggle("export", isOn: $draft.isExport)
            Toggle("注释禁用", isOn: $draft.isCommented)
            Picker("引号", selection: $draft.quoteStyle) {
                Text("无").tag(QuoteStyle.none)
                Text("单引号").tag(QuoteStyle.single)
                Text("双引号").tag(QuoteStyle.double)
            }
            .pickerStyle(.segmented)

            if draft.isManaged {
                Label("此条目位于托管区块（如 conda / 安装器），修改可能被工具覆盖", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Text("预览：\(draft.renderedLinePreservingStyle())")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("应用") {
                    onSave(draft)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!ZshrcParser.isValidKey(draft.key))
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}
