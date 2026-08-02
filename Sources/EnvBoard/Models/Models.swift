import Foundation

// MARK: - Quote style for shell values

enum QuoteStyle: String, Equatable, Sendable {
    case none
    case single
    case double

    func wrap(_ value: String) -> String {
        switch self {
        case .none:
            return value
        case .single:
            let escaped = value.replacingOccurrences(of: "'", with: "'\\''")
            return "'\(escaped)'"
        case .double:
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "$", with: "\\$")
                .replacingOccurrences(of: "`", with: "\\`")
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
            var inner = String(trimmed.dropFirst().dropLast())
            inner = inner
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
                .replacingOccurrences(of: "\\$", with: "$")
                .replacingOccurrences(of: "\\`", with: "`")
            return (.double, inner)
        }
        return (.none, trimmed)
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
