import SwiftUI

struct OverviewView: View {
    @Bindable var store: ConfigStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                statsGrid
                if let doc = store.document, !doc.diagnostics.isEmpty {
                    diagnosticsSection(doc.diagnostics)
                }
                activationHint
                howItWorks
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("总览")
                .font(.largeTitle.bold())
            if let doc = store.document {
                Text(doc.path.path)
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                HStack(spacing: 16) {
                    metaChip(
                        "修改时间",
                        doc.modificationDate.map { Self.dateFormatter.string(from: $0) } ?? "—"
                    )
                    metaChip("大小", ByteCountFormatter.string(fromByteCount: doc.fileSize, countStyle: .file))
                    metaChip("行数", "\(doc.lineCount)")
                }
            }
        }
    }

    private var statsGrid: some View {
        let doc = store.document
        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 140), spacing: 12)],
            spacing: 12
        ) {
            statCard("环境变量", "\(doc?.activeEnvCount ?? 0)", "启用中", icon: "key.fill", color: .blue)
            statCard("已注释", "\(doc?.commentedEnvCount ?? 0)", "禁用条目", icon: "eye.slash", color: .orange)
            statCard("敏感项", "\(doc?.sensitiveCount ?? 0)", "密钥类", icon: "lock.fill", color: .pink)
            statCard("PATH 相关", "\(doc?.pathRelatedCount ?? 0)", "export 条数", icon: "point.topleft.down.to.point.bottomright.curvepath", color: .teal)
            statCard("备份", "\(store.backups.count)", "本地快照", icon: "clock.arrow.circlepath", color: .purple)
            statCard(
                "未保存",
                store.hasUnsavedChanges ? "是" : "否",
                store.hasUnsavedChanges ? "记得保存" : "已同步",
                icon: store.hasUnsavedChanges ? "pencil.circle.fill" : "checkmark.circle.fill",
                color: store.hasUnsavedChanges ? .red : .green
            )
        }
    }

    private func diagnosticsSection(_ items: [DocumentDiagnostic]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("诊断")
                .font(.headline)
            ForEach(items) { d in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: icon(for: d.severity))
                        .foregroundStyle(color(for: d.severity))
                    Text(d.message)
                        .font(.callout)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(color(for: d.severity).opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var activationHint: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("关于「生效」")
                .font(.headline)
            Text("保存只写入 ~/.zshrc。新开终端会自动加载；已打开的终端需要执行 source，或使用工具栏「复制 source」。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let result = store.lastActivation {
                Divider()
                HStack {
                    Image(systemName: result.syntaxOK ? "checkmark.seal.fill" : "xmark.octagon.fill")
                        .foregroundStyle(result.syntaxOK ? .green : .red)
                    Text(result.syntaxMessage)
                        .font(.callout)
                }
                if !result.verifiedValues.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("抽样验证（source 后）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(result.verifiedValues.sorted(by: { $0.key < $1.key }), id: \.key) { kv in
                            Text("\(kv.key)=\(maskIfNeeded(key: kv.key, value: kv.value))")
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
                Text("刷新命令：\(result.sourceCommand)")
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MVP 工作流")
                .font(.headline)
            Label("在「环境变量」页增删改 / 注释禁用", systemImage: "1.circle")
            Label("点「保存」或「保存并生效」（自动备份 + zsh -n）", systemImage: "2.circle")
            Label("新开终端，或对旧终端粘贴 source 命令", systemImage: "3.circle")
            Label("出问题就去「备份」一键回滚", systemImage: "4.circle")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    // MARK: - Bits

    private func statCard(_ title: String, _ value: String, _ subtitle: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Spacer()
            }
            Text(value)
                .font(.title.bold().monospacedDigit())
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func metaChip(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.monospacedDigit())
        }
    }

    private func icon(for s: DocumentDiagnostic.Severity) -> String {
        switch s {
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.circle.fill"
        }
    }

    private func color(for s: DocumentDiagnostic.Severity) -> Color {
        switch s {
        case .info: .blue
        case .warning: .orange
        case .error: .red
        }
    }

    private func maskIfNeeded(key: String, value: String) -> String {
        if store.showSensitiveValues { return value }
        if EnvEntry.looksSensitive(key: key, value: value) {
            return EnvEntry(key: key, value: value, isSensitive: true).maskedValue
        }
        return value
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .medium
        return f
    }()
}
