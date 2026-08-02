import Foundation

/// Local backups under `~/.envboard/backups/`.
final class BackupService: Sendable {
    let rootURL: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.rootURL = home.appendingPathComponent(".envboard", isDirectory: true)
    }

    var backupsDirectory: URL {
        rootURL.appendingPathComponent("backups", isDirectory: true)
    }

    func ensureDirectories() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: rootURL.path)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backupsDirectory.path)
    }

    @discardableResult
    func backup(fileAt source: URL, reason: String) throws -> BackupRecord {
        try ensureDirectories()
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else {
            throw EnvBoardError.fileNotFound(source.path)
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let safeReason = reason
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let name = "zshrc-\(stamp)-\(safeReason).bak"
        let dest = backupsDirectory.appendingPathComponent(name)

        try fm.copyItem(at: source, to: dest)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest.path)

        let attrs = try fm.attributesOfItem(atPath: dest.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let created = (attrs[.creationDate] as? Date) ?? Date()

        return BackupRecord(url: dest, createdAt: created, reason: reason, byteCount: size)
    }

    func listBackups() -> [BackupRecord] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: backupsDirectory,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return items
            .filter { $0.lastPathComponent.hasPrefix("zshrc-") }
            .compactMap { url -> BackupRecord? in
                let vals = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
                let created = vals?.creationDate ?? Date.distantPast
                let size = Int64(vals?.fileSize ?? 0)
                let reason = parseReason(from: url.lastPathComponent)
                return BackupRecord(url: url, createdAt: created, reason: reason, byteCount: size)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Restore backup onto target. Backs up current target first.
    func restore(backup: BackupRecord, onto target: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path) {
            _ = try self.backup(fileAt: target, reason: "pre-restore")
        }
        if fm.fileExists(atPath: target.path) {
            try fm.removeItem(at: target)
        }
        try fm.copyItem(at: backup.url, to: target)
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
    }

    private func parseReason(from filename: String) -> String {
        // zshrc-yyyyMMdd-HHmmss-reason.bak
        let base = filename.replacingOccurrences(of: ".bak", with: "")
        let parts = base.split(separator: "-")
        // zshrc, date, time, reason...
        guard parts.count >= 4 else { return "backup" }
        return parts.dropFirst(3).joined(separator: "-")
    }
}
