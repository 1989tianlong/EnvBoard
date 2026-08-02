import SwiftUI

struct RawView: View {
    @Bindable var store: ConfigStore
    @State private var localSearch = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("原始文件")
                    .font(.title2.bold())
                Spacer()
                Text("MVP 只读预览 — 请在「环境变量」页编辑，避免双写冲突")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            if let doc = store.document {
                ScrollView {
                    // Lazy line view for large files
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(doc.lines.enumerated()), id: \.offset) { index, line in
                            if localSearch.isEmpty || line.localizedCaseInsensitiveContains(localSearch)
                                || "\(index + 1)".contains(localSearch)
                            {
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text("\(index + 1)")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                        .frame(width: 40, alignment: .trailing)
                                    Text(line.isEmpty ? " " : line)
                                        .font(.system(.body, design: .monospaced))
                                        .foregroundStyle(color(for: line))
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.vertical, 2)
                                .padding(.horizontal, 16)
                                .background(highlightBackground(line: line, index: index))
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }
                .background(Color(nsColor: .textBackgroundColor))
            } else {
                ContentUnavailableView("未加载文件", systemImage: "doc")
            }
        }
        .searchable(text: $localSearch, prompt: "在原文中搜索")
    }

    private func color(for line: String) -> Color {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { return .secondary }
        if t.hasPrefix("export ") || t.contains("export ") { return Color(nsColor: .systemBlue) }
        if t.hasPrefix("alias ") { return Color(nsColor: .systemPurple) }
        if t.contains("() {") || t.hasSuffix("() {") { return Color(nsColor: .systemTeal) }
        return .primary
    }

    private func highlightBackground(line: String, index: Int) -> Color {
        if !localSearch.isEmpty, line.localizedCaseInsensitiveContains(localSearch) {
            return Color.yellow.opacity(0.15)
        }
        // Highlight lines that correspond to env entries
        if store.workingEntries.contains(where: { $0.lineIndex == index }) {
            return Color.accentColor.opacity(0.04)
        }
        return .clear
    }
}
