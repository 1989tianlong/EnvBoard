import Foundation

/// Heuristic line/block parser for `.zshrc`.
/// Conservative: unrecognized content is left as raw lines; only high-confidence env assignments become entries.
enum ZshrcParser {
    /// Matches optional comment + optional export + KEY=value
    /// Captures: indent, comment-marker, export?, key, raw value (rest of line, may include trailing comment — kept simple).
    private static let envRegex: NSRegularExpression = {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(
            pattern: #"^([ \t]*)(#)?[ \t]*(export[ \t]+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$"#,
            options: []
        )
    }()

    private static let managedStart = try! NSRegularExpression(
        pattern: #"^#\s*>>>\s*.+>>>\s*$"#,
        options: []
    )
    private static let managedEnd = try! NSRegularExpression(
        pattern: #"^#\s*<<<\s*.+<<<\s*$"#,
        options: []
    )

    static func parse(path: URL, text: String, modificationDate: Date?, fileSize: Int64) -> ZshrcDocument {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        // Keep final empty line semantics: split(omittingEmptySubsequences: false) via components
        let lines = normalized.components(separatedBy: "\n")
        // If file ends with newline, components yields trailing ""; retain it so join restores trailing newline.

        let managedLineFlags = markManagedLines(lines)
        var entries: [EnvEntry] = []
        var diagnostics: [DocumentDiagnostic] = []

        for (index, line) in lines.enumerated() {
            // Skip pure empty / pure comments that aren't env
            if let entry = parseEnvLine(line, lineIndex: index, isManaged: managedLineFlags[index]) {
                // Skip `export PATH` without assignment (bare export)
                if entry.value.isEmpty && !line.contains("=") {
                    continue
                }
                entries.append(entry)
            }
        }

        // Duplicate key warning (active only)
        var seen: [String: Int] = [:]
        for entry in entries where !entry.isCommented {
            if let prev = seen[entry.key] {
                diagnostics.append(
                    DocumentDiagnostic(
                        severity: .warning,
                        message: "重复的环境变量 \(entry.key)（第 \(prev + 1) 行与第 \((entry.lineIndex ?? 0) + 1) 行）"
                    )
                )
            }
            seen[entry.key] = entry.lineIndex ?? 0
        }

        let pathDupes = entries.filter { $0.key == "PATH" && !$0.isCommented }.count
        if pathDupes > 3 {
            diagnostics.append(
                DocumentDiagnostic(
                    severity: .info,
                    message: "检测到 \(pathDupes) 条 PATH 相关 export，建议后续用 PATH 医生整理"
                )
            )
        }

        let overEscaped = lines.indices.filter { ShellEscapeRepair.lineLooksOverEscaped(lines[$0]) }
        if !overEscaped.isEmpty {
            diagnostics.append(
                DocumentDiagnostic(
                    severity: .error,
                    message:
                        "检测到 \(overEscaped.count) 行错误的 \\$ 转义（例如 \\$PATH）。"
                        + "这会阻止变量展开并可能清空系统 PATH。保存时将自动修复。"
                )
            )
        }

        return ZshrcDocument(
            path: path,
            rawText: normalized,
            lines: lines,
            envEntries: entries,
            modificationDate: modificationDate,
            fileSize: fileSize,
            diagnostics: diagnostics
        )
    }

    static func parseEnvLine(_ line: String, lineIndex: Int, isManaged: Bool) -> EnvEntry? {
        let ns = line as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard let match = envRegex.firstMatch(in: line, options: [], range: full) else {
            return nil
        }

        let indent = ns.substring(with: match.range(at: 1))
        let commented = match.range(at: 2).location != NSNotFound
        let isExport = match.range(at: 3).location != NSNotFound
        let key = ns.substring(with: match.range(at: 4))
        var rawValue = ns.substring(with: match.range(at: 5))

        // Strip inline comments only for unquoted values (simple heuristic)
        rawValue = stripInlineComment(rawValue)

        // Ignore function-like or invalid
        if key.isEmpty { return nil }

        // Avoid treating `alias foo=bar` — alias lines don't match because of required KEY form without alias keyword.
        // Avoid `export PATH` alone — no '=' then regex fails.

        // Skip lines that look like array appends or special cases we don't handle
        if rawValue.hasPrefix("(") { return nil }

        let (style, unquoted) = QuoteStyle.detect(from: rawValue.trimmingCharacters(in: .whitespaces))

        // If value empty after strip and original had nothing meaningful, still allow (export FOO=)
        return EnvEntry(
            key: key,
            value: unquoted,
            isExport: isExport,
            isCommented: commented,
            quoteStyle: style,
            lineIndex: lineIndex,
            originalLine: line,
            isSensitive: EnvEntry.looksSensitive(key: key, value: unquoted),
            isManaged: isManaged,
            indent: indent
        )
    }

    /// Mark lines inside managed blocks as non-primary-edit targets.
    private static func markManagedLines(_ lines: [String]) -> [Bool] {
        var flags = Array(repeating: false, count: lines.count)
        var depth = 0
        var envmanMode = false

        for (i, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.contains("Generated for envman") {
                envmanMode = true
            }
            if envmanMode {
                flags[i] = true
                // envman block usually 2–3 lines; end after load.sh line or blank after
                if trimmed.contains("envman/load.sh") || (flags[i] && trimmed.isEmpty && i > 0) {
                    // keep envman until a clearly unrelated line — simple: next 1 lines
                }
            }

            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            if managedStart.firstMatch(in: line, options: [], range: range) != nil {
                depth += 1
                flags[i] = true
                continue
            }
            if depth > 0 {
                flags[i] = true
            }
            if managedEnd.firstMatch(in: line, options: [], range: range) != nil {
                depth = max(0, depth - 1)
            }

            // Reset envman after a few lines past the marker (conservative window of 5 lines)
            if envmanMode {
                // Find start of envman and mark next 4 lines
            }
        }

        // Second pass for envman: mark from "Generated for envman" through load.sh line inclusive
        if let start = lines.firstIndex(where: { $0.contains("Generated for envman") }) {
            for i in start..<min(lines.count, start + 6) {
                flags[i] = true
                if lines[i].contains("envman/load.sh") { break }
            }
        }

        return flags
    }

    private static func stripInlineComment(_ raw: String) -> String {
        let trimmed = raw
        // If starts with quote, don't strip
        let t = trimmed.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("'") || t.hasPrefix("\"") {
            return t
        }
        // Unquoted: cut at first # preceded by whitespace
        if let range = t.range(of: #"\s+#"#, options: .regularExpression) {
            return String(t[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return t
    }

    static func isValidKey(_ key: String) -> Bool {
        let pattern = #"^[A-Za-z_][A-Za-z0-9_]*$"#
        return key.range(of: pattern, options: .regularExpression) != nil
    }
}
