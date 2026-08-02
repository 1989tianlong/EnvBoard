import AppKit
import Foundation

/// Syntax check, env verification, and "make it effective" helpers.
enum ActivateService {
    /// `zsh -n` syntax check (does not execute the file).
    static func syntaxCheck(text: String) -> (ok: Bool, message: String) {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("envboard-syntax-\(UUID().uuidString).zsh")
        defer { try? FileManager.default.removeItem(at: tmp) }

        do {
            try text.write(to: tmp, atomically: true, encoding: .utf8)
        } catch {
            return (false, "无法写入临时文件：\(error.localizedDescription)")
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-n", tmp.path]
        let errPipe = Pipe()
        let outPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = outPipe

        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return (false, error.localizedDescription)
        }

        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if proc.terminationStatus == 0 {
            return (true, "语法检查通过")
        }
        return (false, errText.isEmpty ? "zsh -n 返回 \(proc.terminationStatus)" : errText)
    }

    /// Sample env from a login interactive zsh that sources user config.
    static func verifyKeys(_ keys: [String], zshrcPath: URL) -> [String: String] {
        guard !keys.isEmpty else { return [:] }
        // Emit KEY=value lines after sourcing the config (empty value if unset).
        // Keys are validated as shell identifiers before reaching here.
        let prints = keys.map { key in
            "print -r -- \(key)=${\(key)-}"
        }.joined(separator: "; ")

        let script = """
        setopt no_global_rcs 2>/dev/null
        source \(shellEscape(zshrcPath.path)) 2>/dev/null
        \(prints)
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-c", script]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        // Clean-ish env so we see file effects; keep PATH minimal
        proc.environment = [
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "USER": NSUserName(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "TERM": "dumb",
        ]

        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return [:]
        }

        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        var result: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let k = String(line[..<eq])
            let v = String(line[line.index(after: eq)...])
            result[k] = v
        }
        return result
    }

    static func sourceCommand(for path: URL) -> String {
        "source \(path.path.replacingOccurrences(of: " ", with: "\\ "))"
    }

    static func copySourceCommand(for path: URL) {
        let cmd = sourceCommand(for: path)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
    }

    /// Open a new Terminal.app window (best-effort).
    static func openNewTerminal() {
        let script = """
        tell application "Terminal"
            activate
            do script ""
        end tell
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try? proc.run()
    }

    static func buildActivationResult(
        savedText: String,
        path: URL,
        keysToVerify: [String]
    ) -> ActivationResult {
        let (ok, msg) = syntaxCheck(text: savedText)
        let verified: [String: String]
        if ok {
            verified = verifyKeys(keysToVerify, zshrcPath: path)
        } else {
            verified = [:]
        }
        return ActivationResult(
            syntaxOK: ok,
            syntaxMessage: msg,
            verifiedValues: verified,
            sourceCommand: sourceCommand(for: path)
        )
    }

    private static func shellEscape(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
