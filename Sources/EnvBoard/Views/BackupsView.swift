import SwiftUI

struct BackupsView: View {
    @Bindable var store: ConfigStore
    @State private var restoreTarget: BackupRecord?
    @State private var previewText: String?
    @State private var previewTitle: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("备份")
                    .font(.title2.bold())
                Spacer()
                Button {
                    store.manualBackup()
                } label: {
                    Label("立即备份", systemImage: "plus.circle")
                }
                Button {
                    store.refreshBackups()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            if store.backups.isEmpty {
                ContentUnavailableView(
                    "暂无备份",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("保存前会自动备份；也可手动创建快照。\n目录：~/.envboard/backups/")
                )
            } else {
                List(store.backups) { record in
                    HStack(spacing: 16) {
                        Image(systemName: "doc.badge.clock")
                            .font(.title2)
                            .foregroundStyle(.purple)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Self.dateFormatter.string(from: record.createdAt))
                                .font(.headline)
                            Text(record.url.lastPathComponent)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Text("原因：\(record.reason) · \(ByteCountFormatter.string(fromByteCount: record.byteCount, countStyle: .file))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("预览") {
                            previewTitle = record.url.lastPathComponent
                            previewText = try? String(contentsOf: record.url, encoding: .utf8)
                        }
                        Button("恢复", role: .destructive) {
                            restoreTarget = record
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .confirmationDialog(
            "确认恢复此备份？",
            isPresented: Binding(
                get: { restoreTarget != nil },
                set: { if !$0 { restoreTarget = nil } }
            ),
            presenting: restoreTarget
        ) { record in
            Button("恢复", role: .destructive) {
                store.restoreBackup(record)
                restoreTarget = nil
            }
            Button("取消", role: .cancel) { restoreTarget = nil }
        } message: { record in
            Text("当前 ~/.zshrc 会先再备份一次，然后替换为 \(record.url.lastPathComponent)")
        }
        .sheet(isPresented: Binding(
            get: { previewText != nil },
            set: { if !$0 { previewText = nil } }
        )) {
            VStack(alignment: .leading, spacing: 12) {
                Text(previewTitle)
                    .font(.headline)
                ScrollView {
                    Text(previewText ?? "")
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                Button("关闭") { previewText = nil }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(20)
            .frame(minWidth: 560, minHeight: 400)
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .medium
        return f
    }()
}
