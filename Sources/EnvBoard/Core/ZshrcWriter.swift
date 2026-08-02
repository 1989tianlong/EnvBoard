import Foundation

/// Surgical in-place edits to `.zshrc` lines. Does not reorder the whole file.
enum ZshrcWriter {
    struct EditPlan: Equatable {
        var lines: [String]
        var entries: [EnvEntry]
    }

    /// Apply pending entry mutations onto a copy of document lines.
    static func buildPlan(document: ZshrcDocument, entries: [EnvEntry]) throws -> EditPlan {
        var lines = document.lines
        // Map original lineIndex -> entry for existing rows
        let originalByLine = Dictionary(
            uniqueKeysWithValues: document.envEntries.compactMap { e -> (Int, EnvEntry)? in
                guard let idx = e.lineIndex else { return nil }
                return (idx, e)
            }
        )

        // Entries removed: present in original but not in new list (by id)
        let newIDs = Set(entries.map(\.id))
        let removed = document.envEntries.filter { !newIDs.contains($0.id) }

        // Delete from bottom to top so indices stay valid
        let removedIndices = removed.compactMap(\.lineIndex).sorted(by: >)
        for idx in removedIndices {
            guard lines.indices.contains(idx) else { continue }
            lines.remove(at: idx)
        }

        // After deletions, line indices of remaining entries shift.
        // Rebase: rebuild by matching ids against post-delete document is tricky.
        // Strategy: work on original lines with tombstones, then compact.
        // Simpler approach: start over from original raw, apply ops in order.

        lines = document.lines
        let workingEntries = entries

        // 1) Build set of line indices to delete
        let deleteSet = Set(removed.compactMap(\.lineIndex))

        // 2) For modified existing entries, replace line text at original index
        var replacements: [Int: String] = [:]
        for entry in workingEntries {
            guard let idx = entry.lineIndex else { continue }
            if deleteSet.contains(idx) { continue }
            let newLine = entry.renderedLinePreservingStyle()
            if let original = originalByLine[idx], original.originalLine != newLine || original != entry {
                replacements[idx] = newLine
            } else if let origLine = originalByLine[idx]?.originalLine, origLine != newLine {
                replacements[idx] = newLine
            } else {
                // Even if model equal-ish, ensure comment/value changes applied
                if let orig = originalByLine[idx] {
                    let changed =
                        orig.key != entry.key
                        || orig.value != entry.value
                        || orig.isCommented != entry.isCommented
                        || orig.isExport != entry.isExport
                        || orig.quoteStyle != entry.quoteStyle
                    if changed {
                        replacements[idx] = newLine
                    }
                }
            }
        }

        // 3) Apply replacements
        for (idx, text) in replacements {
            guard lines.indices.contains(idx) else { continue }
            lines[idx] = text
        }

        // 4) Apply deletions (high to low)
        for idx in deleteSet.sorted(by: >) {
            guard lines.indices.contains(idx) else { continue }
            lines.remove(at: idx)
        }

        // 5) Append brand-new entries (no lineIndex)
        let brandNew = workingEntries.filter { $0.lineIndex == nil }
        if !brandNew.isEmpty {
            // Ensure file ends with a newline-friendly structure
            if let last = lines.last, !last.isEmpty {
                // ok
            }
            for entry in brandNew {
                var e = entry
                if e.quoteStyle == .none, needsQuoting(e.value) {
                    e.quoteStyle = .double
                }
                lines.append(e.renderedLinePreservingStyle())
            }
        }

        // Re-parse to refresh entries/line indices would happen outside.
        // Return provisional entries with updated originalLine where possible.
        return EditPlan(lines: lines, entries: workingEntries)
    }

    static func joinLines(_ lines: [String]) -> String {
        // Restore text. If original had trailing newline, components kept "".
        // Always end with newline for POSIX text files.
        if lines.isEmpty { return "\n" }
        if lines.count == 1, lines[0].isEmpty { return "\n" }
        var text = lines.joined(separator: "\n")
        if !text.hasSuffix("\n") {
            text += "\n"
        }
        return text
    }

    static func needsQuoting(_ value: String) -> Bool {
        if value.isEmpty { return true }
        let special = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "#$`\"'\\&|;<>*()[]{}!?"))
        return value.unicodeScalars.contains { special.contains($0) }
    }

    static func validateKey(_ key: String) throws {
        guard ZshrcParser.isValidKey(key) else {
            throw EnvBoardError.invalidKey(key)
        }
    }
}
