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
/// - Highlight: `==text==` in yellow (Obsidian, Typora, iA Writer), other colors as
///   `<mark style="background: palegreen">text</mark>` (see `HighlightColor`).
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
        case highlight(HighlightColor)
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
    /// `==text==`: the yellow highlight.
    static let highlightPattern = try! NSRegularExpression(pattern: "==(?=\\S)([^\\n]*?\\S)==")
    /// `<mark>text</mark>`, optionally `<mark style="background: NAME">`: group 1 is the color, group 2 the text.
    static let markPattern = try! NSRegularExpression(
        pattern: "<mark(?:\\s+style=\"background(?:-color)?:\\s*([^\";]+?)\\s*;?\\s*\")?>([^\\n]+?)</mark>",
        options: .caseInsensitive)

    /// An inline style in a text: the whole match with its marks, and the styled text inside.
    struct InlineSpan: Equatable, Sendable {
        var whole: NSRange
        var inner: NSRange
        var style: Style
    }

    /// Strikethrough, underline and highlights, in the order they appear.
    static func inlineSpans(in text: String) -> [InlineSpan] {
        let string = text as NSString
        let all = NSRange(location: 0, length: string.length)
        var spans: [InlineSpan] = []
        for match in strikethroughPattern.matches(in: text, range: all) {
            spans.append(InlineSpan(whole: match.range, inner: match.range(at: 1), style: .strikethrough))
        }
        for match in underlinePattern.matches(in: text, range: all) {
            spans.append(InlineSpan(whole: match.range, inner: match.range(at: 1), style: .underline))
        }
        for match in highlightPattern.matches(in: text, range: all) {
            spans.append(InlineSpan(whole: match.range, inner: match.range(at: 1), style: .highlight(.yellow)))
        }
        for match in markPattern.matches(in: text, range: all) {
            let colorRange = match.range(at: 1)
            let color = colorRange.location == NSNotFound ? HighlightColor.yellow
                : HighlightColor(cssName: string.substring(with: colorRange))
            spans.append(InlineSpan(whole: match.range, inner: match.range(at: 2), style: .highlight(color)))
        }
        return spans.sorted { $0.whole.location < $1.whole.location }
    }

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
        for span in inlineSpans(in: text) {
            runs.append(Run(range: span.inner, style: span.style))
            runs.append(Run(range: NSRange(location: span.whole.location, length: span.inner.location - span.whole.location),
                            style: .marker))
            runs.append(Run(range: NSRange(location: NSMaxRange(span.inner), length: NSMaxRange(span.whole) - NSMaxRange(span.inner)),
                            style: .marker))
        }
        return runs
    }

    // MARK: Plain text

    /// One line without its Markdown: no heading or list marks, no `~~`, `<u>`, `==` or
    /// `<mark>` tags. Used for file names.
    static func plainLine(_ line: String) -> String {
        var line = line
        for pattern in [headingPattern, listPattern] {
            line = pattern.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length),
                                                    withTemplate: "")
        }
        return stripInlineMarks(line)
    }

    /// `text` with the inline marks removed (inner spans first, so nested marks go too).
    private static func stripInlineMarks(_ text: String) -> String {
        var text = text
        for (pattern, template) in [(strikethroughPattern, "$1"), (underlinePattern, "$1"),
                                    (highlightPattern, "$1"), (markPattern, "$2")] {
            text = pattern.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length),
                                                    withTemplate: template)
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
        var result = AttributedString()
        var position = 0
        // Overlapping spans (one inside the other) are rare; keep the first of each overlap.
        for span in inlineSpans(in: line) where span.whole.location >= position {
            result += AttributedString(nsLine.substring(with: NSRange(location: position, length: span.whole.location - position)))
            var styled = AttributedString(stripInlineMarks(nsLine.substring(with: span.inner)))
            switch span.style {
            case .strikethrough:
                styled.strikethroughStyle = Text.LineStyle.single
            case .underline:
                styled.underlineStyle = Text.LineStyle.single
            case .highlight(let color):
                styled.backgroundColor = color.color
            case .heading, .listMarker, .marker:
                break
            }
            result += styled
            position = NSMaxRange(span.whole)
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

/// The highlight colors in the Format menu. Yellow is written `==text==`; the others as
/// `<mark style="background: NAME">text</mark>` with a light CSS color name, which Obsidian
/// and VS Code's preview show (GitHub shows them all as yellow `<mark>`).
nonisolated enum HighlightColor: String, CaseIterable, Sendable {
    case yellow, green, blue, pink, purple, orange

    /// For the menu.
    var name: String { rawValue.capitalized }

    /// The CSS color written in the Markdown.
    var cssName: String {
        switch self {
        case .yellow: "yellow"
        case .green: "palegreen"
        case .blue: "lightskyblue"
        case .pink: "pink"
        case .purple: "plum"
        case .orange: "peachpuff"
        }
    }

    var openMark: String { self == .yellow ? "==" : "<mark style=\"background: \(cssName)\">" }
    var closeMark: String { self == .yellow ? "==" : "</mark>" }

    /// The color for a CSS name or one of the color names; an unknown one is yellow.
    init(cssName: String) {
        let name = cssName.trimmingCharacters(in: .whitespaces).lowercased()
        self = Self.allCases.first { $0.cssName == name || $0.rawValue == name } ?? .yellow
    }

    /// See-through, so the text stays readable in light and dark mode.
    var color: Color {
        let base: Color = switch self {
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .pink: .pink
        case .purple: .purple
        case .orange: .orange
        }
        return base.opacity(0.35)
    }
}
