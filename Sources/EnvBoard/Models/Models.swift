import Foundation

// MARK: - Quote style for shell values

enum QuoteStyle: String, Equatable, Sendable {
    case none
    case single
    case double

    /// Wrap a shell value for writing back into `.zshrc`.
    ///
    /// **Critical:** For double quotes we intentionally do **not** escape `$` or `` ` ``.
    /// `.zshrc` is executed by the shell; common patterns like
    /// `export PATH="/usr/local/bin:$PATH"` must keep `$PATH` expandable.
    /// Escaping `$` → `\$` turns the reference into a literal and can wipe system PATH
    /// (`/bin`, `/usr/bin`, …). Prefer single quotes when a literal `$` is required.
    func wrap(_ value: String) -> String {
        switch self {
        case .none:
            return value
        case .single:
            let escaped = value.replacingOccurrences(of: "'", with: "'\\''")
            return "'\(escaped)'"
        case .double:
            // Only escape backslash and double-quote so the string stays valid syntax.
            // Leave `$` and backticks alone so shell expansion / command substitution
            // matches what users already wrote in their config.
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\""
        }
    }

    static func detect(from rawValue: String) -> (style: QuoteStyle, unquoted: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            return (.none, trimmed)
        }
        if trimmed.hasPrefix("'"), trimmed.hasSuffix("'") {
            let inner = String(trimmed.dropFirst().dropLast())
            return (.single, inner.replacingOccurrences(of: "'\\''", with: "'"))
        }
        if trimmed.hasPrefix("\""), trimmed.hasSuffix("\"") {
            let inner = String(trimmed.dropFirst().dropLast())
            // Decode only quote/backslash escapes that we re-emit on wrap.
            // Keep `\$` / `` \` `` as written so intentional shell escapes survive a
            // round-trip; `ShellEscapeRepair` separately fixes *over-escaped*
            // `$VAR` patterns that break PATH.
            return (.double, unescapeDoubleQuotedInner(inner))
        }
        return (.none, trimmed)
    }

    /// Unescape `\\` and `\"` inside double quotes (left-to-right, one pass).
    static func unescapeDoubleQuotedInner(_ inner: String) -> String {
        var out = ""
        out.reserveCapacity(inner.count)
        var i = inner.startIndex
        while i < inner.endIndex {
            let ch = inner[i]
            let next = inner.index(after: i)
            if ch == "\\", next < inner.endIndex {
                let n = inner[next]
                if n == "\\" || n == "\"" {
                    out.append(n)
                    i = inner.index(after: next)
                    continue
                }
            }
            out.append(ch)
            i = next
        }
        return out
    }
}

// MARK: - Over-escaped shell variables (PATH killer)

/// Detects and repairs mistaken `\$…` escapes that break shell expansion.
///
/// EnvBoard ≤0.1.0 wrote double-quoted values with **every** `$` escaped
/// (`export PATH="…:\$PATH"`, conda's `\$(…)`). That prevents expansion and can
/// drop `/bin` / `/usr/bin` from the live shell PATH.
enum ShellEscapeRepair {
    /// Matches a backslash that incorrectly shields:
    /// - `$NAME` / `${NAME}` parameter expansion
    /// - `$(…)` command substitution
    /// Replacement removes only the backslash (keeps the `$…` form).
    private static let overEscapedDollar = try! NSRegularExpression(
        pattern: #"\\(?=\$(?:\{[A-Za-z_][A-Za-z0-9_]*\}|[A-Za-z_][A-Za-z0-9_]*|\())"#,
        options: []
    )

    /// True if the line looks like a double-quoted assignment containing bad `\$…`.
    static func lineLooksOverEscaped(_ line: String) -> Bool {
        guard line.contains("\\$") else { return false }
        // Prefer lines that use double quotes (typical export form).
        guard line.contains("\"") else { return false }
        let ns = line as NSString
        return overEscapedDollar.firstMatch(
            in: line,
            options: [],
            range: NSRange(location: 0, length: ns.length)
        ) != nil
    }

    /// Strip over-escaping: `\$PATH` → `$PATH`, `\${x}` → `${x}`, `\$(…)` → `$(…)`.
    static func repairLine(_ line: String) -> String {
        guard line.contains("\\$") else { return line }
        let ns = line as NSString
        let full = NSRange(location: 0, length: ns.length)
        let mutable = NSMutableString(string: line)
        let matches = overEscapedDollar.matches(in: line, options: [], range: full)
        for match in matches.reversed() {
            mutable.replaceCharacters(in: match.range, with: "")
        }
        return mutable as String
    }

    /// Repair all over-escaped lines in a document; returns new lines + count fixed.
    static func repairLines(_ lines: [String]) -> (lines: [String], fixedCount: Int) {
        var out = lines
        var fixed = 0
        for i in out.indices {
            let repaired = repairLine(out[i])
            if repaired != out[i] {
                out[i] = repaired
                fixed += 1
            }
        }
        return (out, fixed)
    }

    static func valueLooksOverEscaped(_ value: String) -> Bool {
        let ns = value as NSString
        return overEscapedDollar.firstMatch(
            in: value,
            options: [],
            range: NSRange(location: 0, length: ns.length)
        ) != nil
    }

    static func repairValue(_ value: String) -> String {
        repairLine(value)
    }
}

// MARK: - Environment entry

struct EnvEntry: Identifiable, Equatable, Sendable {
    var id: UUID
    var key: String
    var value: String
    var isExport: Bool
    var isCommented: Bool
    var quoteStyle: QuoteStyle
    /// 0-based line index in the document. `nil` means a newly added entry not yet written.
    var lineIndex: Int?
    var originalLine: String
    var isSensitive: Bool
    /// Inside a managed block (conda, installer, etc.) — edit with caution / prefer disable.
    var isManaged: Bool
    /// Leading indentation captured from the original line.
    var indent: String

    init(
        id: UUID = UUID(),
        key: String,
        value: String,
        isExport: Bool = true,
        isCommented: Bool = false,
        quoteStyle: QuoteStyle = .double,
        lineIndex: Int? = nil,
        originalLine: String = "",
        isSensitive: Bool = false,
        isManaged: Bool = false,
        indent: String = ""
    ) {
        self.id = id
        self.key = key
        self.value = value
        self.isExport = isExport
        self.isCommented = isCommented
        self.quoteStyle = quoteStyle
        self.lineIndex = lineIndex
        self.originalLine = originalLine
        self.isSensitive = isSensitive || Self.looksSensitive(key: key, value: value)
        self.isManaged = isManaged
        self.indent = indent
    }

    /// Render a single shell line for this entry.
    func renderedLine() -> String {
        let assignment = "\(key)=\(quoteStyle.wrap(value))"
        let body = isExport ? "export \(assignment)" : assignment
        let core = indent + body
        return isCommented ? "# \(core.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespaces)))" : core
    }

    /// Better comment toggle that preserves original formatting when possible.
    func renderedLinePreservingStyle() -> String {
        if let lineIndex, !originalLine.isEmpty, lineIndex >= 0 {
            // If only comment state flipped and key/value unchanged relative to parse, toggle # prefix.
        }
        let assignment = "\(key)=\(quoteStyle.wrap(value))"
        let body = isExport ? "export \(assignment)" : assignment
        if isCommented {
            if originalLine.trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                // Keep structure; rebuild cleanly
                return "\(indent)# \(body)"
            }
            return "\(indent)# \(body)"
        }
        return "\(indent)\(body)"
    }

    var maskedValue: String {
        guard isSensitive, !value.isEmpty else { return value }
        if value.count <= 4 {
            return String(repeating: "•", count: value.count)
        }
        let prefix = value.prefix(3)
        let suffix = value.suffix(2)
        return "\(prefix)…\(suffix)"
    }

    static func looksSensitive(key: String, value: String) -> Bool {
        let upper = key.uppercased()
        let sensitiveTokens = [
            "API_KEY", "APIKEY", "SECRET", "TOKEN", "PASSWORD", "PASSWD",
            "PRIVATE_KEY", "ACCESS_KEY", "AUTH", "CREDENTIAL",
        ]
        if sensitiveTokens.contains(where: { upper.contains($0) }) {
            return true
        }
        let lower = value.lowercased()
        if lower.hasPrefix("sk-") || lower.hasPrefix("rk-") || lower.hasPrefix("ghp_")
            || lower.hasPrefix("xox") || lower.hasPrefix("ntn_") || lower.hasPrefix("tvly-")
        {
            return true
        }
        return false
    }
}

// MARK: - Document diagnostics

struct DocumentDiagnostic: Identifiable, Equatable, Sendable {
    enum Severity: String, Sendable {
        case info
        case warning
        case error
    }

    var id: UUID = UUID()
    var severity: Severity
    var message: String
}

// MARK: - Parsed document

struct ZshrcDocument: Equatable, Sendable {
    var path: URL
    var rawText: String
    /// Line contents without trailing newlines (LF normalized on load).
    var lines: [String]
    var envEntries: [EnvEntry]
    var modificationDate: Date?
    var fileSize: Int64
    var diagnostics: [DocumentDiagnostic]

    var lineCount: Int { lines.count }

    var activeEnvCount: Int {
        envEntries.filter { !$0.isCommented }.count
    }

    var commentedEnvCount: Int {
        envEntries.filter(\.isCommented).count
    }

    var sensitiveCount: Int {
        envEntries.filter(\.isSensitive).count
    }

    var pathRelatedCount: Int {
        envEntries.filter { $0.key == "PATH" || $0.key.hasSuffix("_PATH") }.count
    }
}

// MARK: - Backup record

struct BackupRecord: Identifiable, Equatable, Sendable {
    var id: String { url.path }
    var url: URL
    var createdAt: Date
    var reason: String
    var byteCount: Int64
}

// MARK: - Activation / verify result

struct ActivationResult: Equatable, Sendable {
    var syntaxOK: Bool
    var syntaxMessage: String
    var verifiedValues: [String: String]
    var sourceCommand: String
}

enum EnvBoardError: LocalizedError, Equatable {
    case fileNotFound(String)
    case unreadable(String)
    case syntaxCheckFailed(String)
    case writeFailed(String)
    case externalModification
    case invalidKey(String)

    var errorDescription: String? {
        switch self {
        case .fileNotFound(let p): return "找不到配置文件：\(p)"
        case .unreadable(let p): return "无法读取：\(p)"
        case .syntaxCheckFailed(let m): return "zsh 语法检查失败：\n\(m)"
        case .writeFailed(let m): return "写入失败：\(m)"
        case .externalModification: return "文件已在外部被修改，请先刷新再保存"
        case .invalidKey(let k): return "无效的环境变量名：\(k)"
        }
    }
}
