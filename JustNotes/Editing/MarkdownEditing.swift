import Foundation

/// A formatting command from the editor's **Format** menu.
nonisolated enum FormatAction: Equatable, Sendable {
    /// A heading level from 1 to 6, or nil for normal text.
    case heading(Int?)
    case bulletList
    case numberedList
    case underline
    case strikethrough
    /// Highlights the selection in a color, or removes its highlight when nil.
    case highlight(HighlightColor?)
}

/// Turns formatting commands and Return in lists into `CodeEdit`s on Markdown text (see
/// `MarkdownStyling` for the syntax). Pure, so it can be tested; the text view applies the
/// edit like typing, so it can be undone.
nonisolated enum MarkdownEditing {
    static func edit(for action: FormatAction, in text: String, selection: NSRange) -> CodeEdit {
        switch action {
        case .heading(let level): setHeading(level, in: text, selection: selection)
        case .bulletList: toggleList(numbered: false, in: text, selection: selection)
        case .numberedList: toggleList(numbered: true, in: text, selection: selection)
        case .underline: toggleInline(open: "<u>", close: "</u>", in: text, selection: selection)
        case .strikethrough: toggleInline(open: "~~", close: "~~", in: text, selection: selection)
        case .highlight(let color): highlight(color, in: text, selection: selection)
        }
    }

    // MARK: Lines

    /// Makes the selected lines headings of `level` (or normal text when nil). Lines that are
    /// already that heading go back to normal text, so the same command switches it off.
    /// A heading replaces a list mark.
    static func setHeading(_ level: Int?, in text: String, selection: NSRange) -> CodeEdit {
        let lines = selectedLines(in: text, selection: selection)
        let allAlready = level != nil && lines.contents.allSatisfy { headingLevel(of: $0) == level }
        let prefix = (allAlready ? nil : level).map { String(repeating: "#", count: $0) + " " } ?? ""
        return rewrite(lines, in: text, selection: selection) { line, _ in
            prefix + strippingLineMarks(line)
        }
    }

    /// Makes the selected lines a bulleted (`- `) or numbered (`1. `, `2. `…) list, or plain
    /// lines again when they all already are that kind of list. Empty lines in a selection of
    /// several lines are left empty; a single empty line gets a mark to start typing after.
    static func toggleList(numbered: Bool, in text: String, selection: NSRange) -> CodeEdit {
        let lines = selectedLines(in: text, selection: selection)
        let listed = lines.contents.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty || lines.contents.count == 1 }
        let allAlready = !listed.isEmpty && listed.allSatisfy { listKind(of: $0) == (numbered ? .numbered : .bullet) }
        var number = 0
        return rewrite(lines, in: text, selection: selection) { line, isOnlyLine in
            let content = strippingLineMarks(line)
            if allAlready { return content }
            if content.trimmingCharacters(in: .whitespaces).isEmpty && !isOnlyLine { return content }
            number += 1
            return (numbered ? "\(number). " : "- ") + content
        }
    }

    // MARK: Inline

    /// Wraps the selection in `open` / `close`, or unwraps it when it's already wrapped (the
    /// marks inside the selection or right around it). With no selection, inserts the pair
    /// with the cursor between, or removes an empty pair the cursor is in.
    static func toggleInline(open: String, close: String, in text: String, selection: NSRange) -> CodeEdit {
        let string = text as NSString
        let selection = clamped(selection, in: string)
        if let wrap = existingWrap(open: open, close: close, in: string, selection: selection) {
            return unwrap(wrap, in: string)
        }
        return CodeEdit(range: selection, replacement: open + string.substring(with: selection) + close,
                        selection: NSRange(location: selection.location + (open as NSString).length, length: selection.length))
    }

    /// Highlights the selection in `color`. A selection that's already highlighted gets the
    /// new color, or loses its highlight when it's the same color or `color` is nil. With no
    /// selection, inserts an empty highlight at the cursor (or removes the one it's in).
    static func highlight(_ color: HighlightColor?, in text: String, selection: NSRange) -> CodeEdit {
        let string = text as NSString
        let selection = clamped(selection, in: string)

        for existing in HighlightColor.allCases {
            guard let wrap = existingWrap(open: existing.openMark, close: existing.closeMark, in: string, selection: selection)
            else { continue }
            guard let color, color != existing else { return unwrap(wrap, in: string) }
            let inner = string.substring(with: wrap.inner)
            return CodeEdit(range: wrap.whole, replacement: color.openMark + inner + color.closeMark,
                            selection: NSRange(location: wrap.whole.location + (color.openMark as NSString).length,
                                               length: wrap.inner.length))
        }

        guard let color else {
            // Nothing to remove: change nothing, keep the selection.
            return CodeEdit(range: NSRange(location: selection.location, length: 0), replacement: "", selection: selection)
        }
        return CodeEdit(range: selection, replacement: color.openMark + string.substring(with: selection) + color.closeMark,
                        selection: NSRange(location: selection.location + (color.openMark as NSString).length,
                                           length: selection.length))
    }

    /// Marks already around the selection: selected with it ("«~~word~~»") or right
    /// around it or the cursor ("~~«word»~~"). `whole` includes the marks, `inner` doesn't.
    private static func existingWrap(open: String, close: String, in string: NSString,
                                     selection: NSRange) -> (whole: NSRange, inner: NSRange)? {
        let openLength = (open as NSString).length
        let closeLength = (close as NSString).length
        let selected = string.substring(with: selection)
        if selection.length >= openLength + closeLength, selected.hasPrefix(open), selected.hasSuffix(close) {
            return (selection, NSRange(location: selection.location + openLength,
                                       length: selection.length - openLength - closeLength))
        }
        let before = NSRange(location: selection.location - openLength, length: openLength)
        let after = NSRange(location: NSMaxRange(selection), length: closeLength)
        if before.location >= 0, NSMaxRange(after) <= string.length,
           string.substring(with: before).caseInsensitiveCompare(open) == .orderedSame,
           string.substring(with: after).caseInsensitiveCompare(close) == .orderedSame {
            return (NSRange(location: before.location, length: openLength + selection.length + closeLength), selection)
        }
        return nil
    }

    /// Removes the marks and selects the text that was inside them.
    private static func unwrap(_ wrap: (whole: NSRange, inner: NSRange), in string: NSString) -> CodeEdit {
        CodeEdit(range: wrap.whole, replacement: string.substring(with: wrap.inner),
                 selection: NSRange(location: wrap.whole.location, length: wrap.inner.length))
    }

    // MARK: Return in lists

    /// Return at the end of a list item starts the next item (`- ` again, or the next number,
    /// with the same indentation). Return on an empty item ends the list: the mark is removed.
    /// nil outside lists, so the text view types a plain new line.
    static func newLine(in text: String, range: NSRange) -> CodeEdit? {
        let string = text as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= string.length else { return nil }
        let lineRange = string.lineRange(for: NSRange(location: range.location, length: 0))
        let lineStart = lineRange.location
        let beforeCursor = string.substring(with: NSRange(location: lineStart, length: range.location - lineStart))
        let all = NSRange(location: 0, length: (beforeCursor as NSString).length)
        guard let match = MarkdownStyling.listPattern.firstMatch(in: beforeCursor, range: all) else { return nil }

        let nsBefore = beforeCursor as NSString
        let indent = nsBefore.substring(with: match.range(at: 1))
        let marker = nsBefore.substring(with: match.range(at: 2))
        let itemText = nsBefore.substring(from: NSMaxRange(match.range))
        let afterCursor = string.substring(with: NSRange(location: NSMaxRange(range),
                                                         length: NSMaxRange(lineRange) - NSMaxRange(range)))
            .trimmingCharacters(in: .newlines)

        // An empty item: Return ends the list.
        if itemText.trimmingCharacters(in: .whitespaces).isEmpty && afterCursor.trimmingCharacters(in: .whitespaces).isEmpty {
            let markRange = NSRange(location: lineStart, length: match.range.length)
            return CodeEdit(range: markRange, replacement: "", selection: NSRange(location: lineStart, length: 0))
        }

        let next: String
        if let number = Int(marker.dropLast()), let delimiter = marker.last {
            next = "\(number + 1)\(delimiter)"
        } else {
            next = marker
        }
        let insertion = "\n" + indent + next + " "
        return CodeEdit(range: range, replacement: insertion,
                        selection: NSRange(location: range.location + (insertion as NSString).length, length: 0))
    }

    // MARK: Helpers

    enum ListKind: Equatable { case bullet, numbered }

    static func headingLevel(of line: String) -> Int? {
        let all = NSRange(location: 0, length: (line as NSString).length)
        return MarkdownStyling.headingPattern.firstMatch(in: line, range: all)?.range(at: 1).length
    }

    static func listKind(of line: String) -> ListKind? {
        let all = NSRange(location: 0, length: (line as NSString).length)
        guard let match = MarkdownStyling.listPattern.firstMatch(in: line, range: all) else { return nil }
        let marker = (line as NSString).substring(with: match.range(at: 2))
        return marker.first?.isNumber == true ? .numbered : .bullet
    }

    /// The line without a heading or list mark (keeping a list's indentation off too).
    static func strippingLineMarks(_ line: String) -> String {
        var line = line
        for pattern in [MarkdownStyling.headingPattern, MarkdownStyling.listPattern] {
            let all = NSRange(location: 0, length: (line as NSString).length)
            if let match = pattern.firstMatch(in: line, range: all) {
                line = (line as NSString).replacingCharacters(in: match.range, with: "")
            }
        }
        return line
    }

    private struct Lines {
        /// The selected lines' range, without the last line's line break.
        var range: NSRange
        var contents: [String]
    }

    private static func selectedLines(in text: String, selection: NSRange) -> Lines {
        let string = text as NSString
        let selection = clamped(selection, in: string)
        var range = string.lineRange(for: selection)
        // A selection ending at the start of a line doesn't include that line.
        if selection.length > 0, NSMaxRange(selection) == range.location + range.length,
           NSMaxRange(selection) > 0, string.character(at: NSMaxRange(selection) - 1) == 0x0A {
            range = string.lineRange(for: NSRange(location: selection.location, length: selection.length - 1))
        }
        if range.length > 0, string.character(at: NSMaxRange(range) - 1) == 0x0A {
            range.length -= 1
        }
        return Lines(range: range, contents: string.substring(with: range).components(separatedBy: "\n"))
    }

    /// Replaces each selected line with `transform(line, isOnlyLine)`. With one line the
    /// cursor keeps its place in the line's text; with several, the new lines are selected.
    private static func rewrite(_ lines: Lines, in text: String, selection: NSRange,
                                transform: (String, Bool) -> String) -> CodeEdit {
        let isOnlyLine = lines.contents.count == 1
        let newLines = lines.contents.map { transform($0, isOnlyLine) }
        let replacement = newLines.joined(separator: "\n")
        let newLength = (replacement as NSString).length

        guard isOnlyLine, let old = lines.contents.first, let new = newLines.first else {
            return CodeEdit(range: lines.range, replacement: replacement,
                            selection: NSRange(location: lines.range.location, length: newLength))
        }
        let oldMarks = (old as NSString).length - (strippingLineMarks(old) as NSString).length
        let newMarks = (new as NSString).length - (strippingLineMarks(new) as NSString).length
        let offsetInText = max(0, selection.location - lines.range.location - oldMarks)
        let location = min(lines.range.location + newMarks + offsetInText, lines.range.location + newLength)
        let length = min(selection.length, lines.range.location + newLength - location)
        return CodeEdit(range: lines.range, replacement: replacement, selection: NSRange(location: location, length: max(0, length)))
    }

    private static func clamped(_ range: NSRange, in string: NSString) -> NSRange {
        let location = min(max(range.location == NSNotFound ? string.length : range.location, 0), string.length)
        return NSRange(location: location, length: min(max(range.length, 0), string.length - location))
    }
}
