import Foundation
import SwiftUI

/// The Markdown a note's text can use, and how it's shown. The text itself stays plain
/// Markdown (what search, summaries and the export use); the editor styles it as you type
/// and the cards show it without the marks.
///
/// - Headings: `# ` to `###### ` at the start of a line (levels 1 to 6, like HTML's h1–h6).
/// - Lists: `- ` (also `* ` and `• `) for bullets, `1. ` (or `1) `) for numbers, optionally indented.
/// - Strikethrough: `~~text~~` (GitHub Markdown).
/// - Underline: `<u>text</u>` (Markdown has none; the HTML tag works in Obsidian, GitHub, VS Code).
nonisolated enum MarkdownStyling {
    enum Style: Equatable, Sendable {
        /// A whole heading line, marks included.
        case heading(Int)
        /// A list's `-` / `1.` and the space after it.
        case listMarker
        /// `#`, `~~`, `<u>`, `</u>`: shown dimmed in the editor, hidden on cards.
        case marker
        case strikethrough
        case underline
    }

    struct Run: Equatable, Sendable {
        var range: NSRange
        var style: Style
    }

    static let headingPattern = try! NSRegularExpression(pattern: "^(#{1,6})[ \\t]+", options: .anchorsMatchLines)
    static let listPattern = try! NSRegularExpression(
        pattern: "^([ \\t]*)([-*•]|[0-9]{1,9}[.)])[ \\t]+", options: .anchorsMatchLines)
    static let strikethroughPattern = try! NSRegularExpression(pattern: "~~(?=\\S)([^\\n]*?\\S)~~")
    static let underlinePattern = try! NSRegularExpression(pattern: "<u>([^\\n]+?)</u>", options: .caseInsensitive)

    /// Where to apply each style, in UTF-16 ranges of `text`. Headings come first, so their
    /// font is set before the marks inside them are dimmed.
    static func runs(in text: String) -> [Run] {
        let string = text as NSString
        let all = NSRange(location: 0, length: string.length)
        var runs: [Run] = []

        for match in headingPattern.matches(in: text, range: all) {
            let line = string.lineRange(for: NSRange(location: match.range.location, length: 0))
            runs.append(Run(range: trimmingNewline(line, in: string), style: .heading(match.range(at: 1).length)))
            runs.append(Run(range: match.range, style: .marker))
        }
        for match in listPattern.matches(in: text, range: all) {
            let indent = match.range(at: 1)
            runs.append(Run(range: NSRange(location: NSMaxRange(indent), length: match.range.length - indent.length),
                            style: .listMarker))
        }
        for (pattern, style, open, close) in [(strikethroughPattern, Style.strikethrough, 2, 2),
                                              (underlinePattern, Style.underline, 3, 4)] {
            for match in pattern.matches(in: text, range: all) {
                runs.append(Run(range: match.range(at: 1), style: style))
                runs.append(Run(range: NSRange(location: match.range.location, length: open), style: .marker))
                runs.append(Run(range: NSRange(location: NSMaxRange(match.range) - close, length: close), style: .marker))
            }
        }
        return runs
    }

    // MARK: Plain text

    /// One line without its Markdown: no heading or list marks, no `~~` or `<u>` tags.
    /// Used for file names.
    static func plainLine(_ line: String) -> String {
        var line = line
        for pattern in [headingPattern, listPattern] {
            line = pattern.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length),
                                                    withTemplate: "")
        }
        return stripInlineMarks(line)
    }

    private static func stripInlineMarks(_ text: String) -> String {
        var text = text
        for pattern in [strikethroughPattern, underlinePattern] {
            text = pattern.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length),
                                                    withTemplate: "$1")
        }
        return text
    }

    // MARK: Cards

    /// The text for a card, without the marks: headings bold (bigger for levels 1–2),
    /// bullets as "•", struck-through and underlined text styled.
    static func cardText(_ text: String) -> AttributedString {
        var result = AttributedString()
        let lines = text.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            if index > 0 {
                result += AttributedString("\n")
            }
            result += cardLine(line)
        }
        return result
    }

    private static func cardLine(_ line: String) -> AttributedString {
        let nsLine = line as NSString
        let all = NSRange(location: 0, length: nsLine.length)

        if let heading = headingPattern.firstMatch(in: line, range: all) {
            var styled = inlineStyled(nsLine.substring(from: NSMaxRange(heading.range)))
            let level = heading.range(at: 1).length
            // SwiftUI's types, written out: UIKit / AppKit have attributes with the same names.
            styled.font = level <= 2 ? Font.headline : Font.subheadline.bold()
            return styled
        }
        if let item = listPattern.firstMatch(in: line, range: all) {
            let indent = nsLine.substring(with: item.range(at: 1))
            let marker = nsLine.substring(with: item.range(at: 2))
            let shown = "-*•".contains(marker) ? "•" : marker
            return AttributedString("\(indent)\(shown) ") + inlineStyled(nsLine.substring(from: NSMaxRange(item.range)))
        }
        return inlineStyled(line)
    }

    /// `line` with `~~` and `<u>` removed and their text styled.
    private static func inlineStyled(_ line: String) -> AttributedString {
        let nsLine = line as NSString
        let all = NSRange(location: 0, length: nsLine.length)
        var spans: [(range: NSRange, inner: NSRange, style: Style)] = []
        for match in strikethroughPattern.matches(in: line, range: all) {
            spans.append((match.range, match.range(at: 1), .strikethrough))
        }
        for match in underlinePattern.matches(in: line, range: all) {
            spans.append((match.range, match.range(at: 1), .underline))
        }
        // Overlapping spans (one inside the other) are rare; keep the first of each overlap.
        spans.sort { $0.range.location < $1.range.location }

        var result = AttributedString()
        var position = 0
        for span in spans where span.range.location >= position {
            result += AttributedString(nsLine.substring(with: NSRange(location: position, length: span.range.location - position)))
            var styled = AttributedString(stripInlineMarks(nsLine.substring(with: span.inner)))
            if span.style == .strikethrough {
                styled.strikethroughStyle = Text.LineStyle.single
            } else {
                styled.underlineStyle = Text.LineStyle.single
            }
            result += styled
            position = NSMaxRange(span.range)
        }
        result += AttributedString(nsLine.substring(from: position))
        return result
    }

    private static func trimmingNewline(_ range: NSRange, in string: NSString) -> NSRange {
        var range = range
        while range.length > 0 {
            let last = string.character(at: NSMaxRange(range) - 1)
            guard last == 0x0A || last == 0x0D else { break }
            range.length -= 1
        }
        return range
    }
}
