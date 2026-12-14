//
//  NoteMarkdown.swift
//  MeadowHub
//
//  Notes are plain text with markdown lists, shared with the Meadow and the
//  web: "- item", "- [ ] to do", "- [x] done", two spaces per indent level.
//  A port of meadow-web's src/utils/note-markdown.ts. Offsets are UTF-16,
//  to match UITextView's NSRanges.
//

import Foundation

nonisolated enum NoteMarkdown {
    enum Marker: Equatable {
        case bullet
        case unchecked
        case checked
    }

    struct ListLine: Equatable {
        /// Line start / end (before the newline).
        let start: Int
        let end: Int
        /// Leading spaces.
        let indent: Int
        let marker: Marker
        /// Where the text after "- [ ] " starts.
        let prefixEnd: Int

        var level: Int { indent / indentWidth }
    }

    struct Line: Equatable {
        let start: Int
        let text: String
        let list: ListLine?
    }

    struct Edit: Equatable {
        let text: String
        let caret: Int
    }

    static let indentWidth = 2
    private static let bulletPrefix = "- "
    private static let uncheckedPrefix = "- [ ] "

    private static let listPrefix = try! NSRegularExpression(pattern: "^( *)[-*] (?:\\[([ xX])\\] )?")
    private static let brokenChecklist = try! NSRegularExpression(pattern: "^ *[-*] ?[\\[\\]][ \\[\\]xX]*$")
    private static let checklistShortcut = try! NSRegularExpression(pattern: "^( *)(?:[-*] )?\\[ ?\\] ")

    // MARK: Parsing

    static func lines(_ text: String) -> [Line] {
        let ns = text as NSString
        var start = 0
        return text.components(separatedBy: "\n").map { lineText in
            let line = Line(start: start, text: lineText, list: listLine(ns, at: start))
            start += (lineText as NSString).length + 1
            return line
        }
    }

    static func listLine(_ text: NSString, at lineStart: Int) -> ListLine? {
        let end = lineEnd(text, lineStart)
        let line = text.substring(with: NSRange(location: lineStart, length: end - lineStart))
        guard let match = listPrefix.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else {
            return nil
        }
        let indent = match.range(at: 1).length
        let marker: Marker
        if match.range(at: 2).location == NSNotFound {
            marker = .bullet
        } else {
            marker = (line as NSString).substring(with: match.range(at: 2)) == " " ? .unchecked : .checked
        }
        return ListLine(start: lineStart, end: end, indent: indent, marker: marker, prefixEnd: lineStart + match.range.length)
    }

    /// "- [" with nothing valid after it: the web hides these half-typed lines' markers.
    static func isBrokenChecklist(_ line: ListLine, in text: NSString) -> Bool {
        guard line.marker == .bullet else { return false }
        let raw = text.substring(with: NSRange(location: line.start, length: line.end - line.start))
        return brokenChecklist.firstMatch(in: raw, range: NSRange(location: 0, length: (raw as NSString).length)) != nil
    }

    // MARK: Checkboxes

    /// Flips "[ ]" ↔ "[x]" on the line starting at `lineStart`.
    static func toggleCheckbox(_ text: String, lineStart: Int) -> String? {
        let ns = text as NSString
        guard let line = listLine(ns, at: lineStart), line.marker != .bullet else { return nil }
        let offset = line.start + line.indent + 3 // "- ["
        return ns.replacingCharacters(in: NSRange(location: offset, length: 1), with: line.marker == .unchecked ? "x" : " ")
    }

    // MARK: Editing

    /// Given the text before and after a keystroke and the caret after it,
    /// applies list behavior: continue lists on Enter, end them on an empty
    /// item, outdent / remove markers on backspace, "[] " → checkbox.
    static func applyListEditing(old: String, new: String, caret: Int) -> Edit? {
        let oldNS = old as NSString, newNS = new as NSString
        guard let change = findChange(old: oldNS, new: newNS, caret: caret) else { return nil }
        let newlines = change.inserted.components(separatedBy: "\n").count - 1

        if change.inserted.hasSuffix("\n") && newlines == 1 {
            return continueList(newNS, caret: caret)
        }
        if change.inserted.isEmpty && change.removed > 0 {
            return outdentOrRemovePrefix(oldNS, change: change) ?? removeBrokenCheckbox(newNS, caret: caret)
        }
        if !change.inserted.isEmpty && newlines == 0 {
            return expandChecklistShortcut(newNS, changeStart: change.start, caret: caret)
        }
        return nil
    }

    private struct Change {
        let start: Int
        let inserted: String
        let removed: Int
    }

    private static func findChange(old: NSString, new: NSString, caret: Int) -> Change? {
        guard caret <= new.length else { return nil }
        let afterCaret = new.substring(from: caret)
        guard (old as String).hasSuffix(afterCaret) || afterCaret.isEmpty else { return nil }
        let oldChangeEnd = old.length - (afterCaret as NSString).length
        guard oldChangeEnd >= 0 else { return nil }

        let a = old.substring(to: oldChangeEnd) as NSString
        let b = new.substring(to: caret) as NSString
        var start = 0
        let limit = min(a.length, b.length)
        while start < limit && a.character(at: start) == b.character(at: start) { start += 1 }

        return Change(start: start, inserted: b.substring(from: start), removed: oldChangeEnd - start)
    }

    private static func continueList(_ text: NSString, caret: Int) -> Edit? {
        guard let line = listLine(text, at: lineStart(text, caret - 1)) else { return nil }
        if line.prefixEnd == line.end {
            // Enter on an empty item ends the list.
            return Edit(text: text.replacingCharacters(in: NSRange(location: line.start, length: caret - line.start), with: ""),
                        caret: line.start)
        }
        let prefix = String(repeating: " ", count: line.indent) + (line.marker == .bullet ? bulletPrefix : uncheckedPrefix)
        return Edit(text: text.replacingCharacters(in: NSRange(location: caret, length: 0), with: prefix),
                    caret: caret + (prefix as NSString).length)
    }

    private static func outdentOrRemovePrefix(_ old: NSString, change: Change) -> Edit? {
        guard change.removed == 1,
              let line = listLine(old, at: lineStart(old, change.start)),
              change.start + 1 == line.prefixEnd
        else { return nil }

        if line.indent == 0 {
            return Edit(text: old.replacingCharacters(in: NSRange(location: line.start, length: line.prefixEnd - line.start), with: ""),
                        caret: line.start)
        }
        let outdent = min(indentWidth, line.indent)
        return Edit(text: old.replacingCharacters(in: NSRange(location: line.start, length: outdent), with: ""),
                    caret: line.prefixEnd - outdent)
    }

    private static func removeBrokenCheckbox(_ text: NSString, caret: Int) -> Edit? {
        let start = lineStart(text, caret)
        let before = text.substring(with: NSRange(location: start, length: caret - start))
        let range = NSRange(location: 0, length: (before as NSString).length)
        let isCompletePrefix = listPrefix.firstMatch(in: before, range: range)?.range.length == range.length
        guard !isCompletePrefix, brokenChecklist.firstMatch(in: before, range: range) != nil else { return nil }
        return Edit(text: text.replacingCharacters(in: NSRange(location: start, length: caret - start), with: ""), caret: start)
    }

    private static func expandChecklistShortcut(_ text: NSString, changeStart: Int, caret: Int) -> Edit? {
        let start = lineStart(text, changeStart)
        let line = text.substring(with: NSRange(location: start, length: lineEnd(text, start) - start))
        guard let match = checklistShortcut.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else {
            return nil
        }
        let shortcutEnd = start + match.range.length
        guard shortcutEnd > changeStart && shortcutEnd <= caret else { return nil }

        let indent = (line as NSString).substring(with: match.range(at: 1))
        let prefix = indent + uncheckedPrefix
        return Edit(text: text.replacingCharacters(in: NSRange(location: start, length: match.range.length), with: prefix),
                    caret: caret + (prefix as NSString).length - match.range.length)
    }

    // MARK: Helpers

    static func lineStart(_ text: NSString, _ offset: Int) -> Int {
        guard offset > 0 else { return 0 }
        let range = text.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: min(offset, text.length)))
        return range.location == NSNotFound ? 0 : range.location + 1
    }

    static func lineEnd(_ text: NSString, _ lineStart: Int) -> Int {
        let range = text.range(of: "\n", range: NSRange(location: lineStart, length: text.length - lineStart))
        return range.location == NSNotFound ? text.length : range.location
    }
}
