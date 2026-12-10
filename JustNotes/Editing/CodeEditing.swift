import Foundation

/// A change for a text view to make instead of the one the user typed (or for a Format
/// command): replace `range` (UTF-16, like `NSRange` in UIKit and AppKit) with
/// `replacement`, then select `selection`. Used by `CodeEditing` and `MarkdownEditing`.
nonisolated struct CodeEdit: Equatable, Sendable {
    var range: NSRange
    var replacement: String
    var selection: NSRange
}

/// IDE-style typing help for code snippets, kept apart from the text views so it can be tested:
/// - typing `{ [ ( < " '` adds the closing character and puts the cursor between them;
/// - with text selected, the pair goes around the selection;
/// - typing a closing character right before the same one steps over it;
/// - Backspace between an empty pair deletes both;
/// - Return keeps the line's indentation, and between `{}` / `[]` / `()` opens an indented line;
/// - Tab inserts four spaces.
nonisolated enum CodeEditing {
    static let pairs: [String: String] = ["{": "}", "[": "]", "(": ")", "<": ">", "\"": "\"", "'": "'"]
    static let closers: Set<String> = ["}", "]", ")", ">", "\"", "'"]
    static let indentUnit = "    "

    /// The edit to make when the user replaces `range` of `text` with `replacement`, or nil
    /// to let the text view do it as usual.
    static func edit(in text: String, range: NSRange, replacement: String) -> CodeEdit? {
        let string = text as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= string.length else { return nil }
        let before = character(in: string, at: range.location - 1)
        let after = character(in: string, at: NSMaxRange(range))

        switch replacement {
        case "":
            return deletePair(in: string, range: range)
        case "\n":
            return newLine(in: string, range: range, before: before, after: after)
        case "\t" where range.length == 0:
            return CodeEdit(range: range, replacement: indentUnit,
                            selection: NSRange(location: range.location + (indentUnit as NSString).length, length: 0))
        default:
            break
        }
        guard (replacement as NSString).length == 1 else { return nil }

        // Step over a closing character that's already there.
        if range.length == 0, closers.contains(replacement), after == replacement {
            return CodeEdit(range: NSRange(location: range.location, length: 0), replacement: "",
                            selection: NSRange(location: range.location + 1, length: 0))
        }

        guard let closer = pairs[replacement] else { return nil }

        // Wrap the selection, keeping it selected.
        if range.length > 0 {
            let selected = string.substring(with: range)
            return CodeEdit(range: range, replacement: replacement + selected + closer,
                            selection: NSRange(location: range.location + 1, length: range.length))
        }

        guard shouldPair(replacement, before: before, after: after) else { return nil }
        return CodeEdit(range: range, replacement: replacement + closer,
                        selection: NSRange(location: range.location + 1, length: 0))
    }

    /// Pairs only where a closing character is likely wanted: before the end of the line,
    /// a space or another closing character, not right before a word (`(|word`).
    /// Quotes don't pair after a letter or digit (`don't`), `<` doesn't pair after a space
    /// (`a < b`).
    private static func shouldPair(_ opener: String, before: String?, after: String?) -> Bool {
        if let after, !isWhitespace(after), !closers.contains(after) {
            return false
        }
        switch opener {
        case "\"", "'":
            if let before, isWordCharacter(before) || before == opener { return false }
        case "<":
            if let before, before == " " || before == "\t" { return false }
        default:
            break
        }
        return true
    }

    private static func deletePair(in string: NSString, range: NSRange) -> CodeEdit? {
        guard range.length == 1,
              let deleted = character(in: string, at: range.location),
              let closer = pairs[deleted],
              character(in: string, at: range.location + 1) == closer else { return nil }
        return CodeEdit(range: NSRange(location: range.location, length: 2), replacement: "",
                        selection: NSRange(location: range.location, length: 0))
    }

    private static func newLine(in string: NSString, range: NSRange, before: String?, after: String?) -> CodeEdit? {
        let indent = indentation(of: string, at: range.location)
        let opensBlock = before == "{" || before == "[" || before == "("
        let closesBlock = opensBlock && after == pairs[before ?? ""]

        let replacement: String
        let cursor: Int
        if closesBlock {
            let firstLine = "\n" + indent + indentUnit
            replacement = firstLine + "\n" + indent
            cursor = range.location + (firstLine as NSString).length
        } else if opensBlock {
            replacement = "\n" + indent + indentUnit
            cursor = range.location + (replacement as NSString).length
        } else if !indent.isEmpty {
            replacement = "\n" + indent
            cursor = range.location + (replacement as NSString).length
        } else {
            return nil
        }
        return CodeEdit(range: range, replacement: replacement, selection: NSRange(location: cursor, length: 0))
    }

    /// The spaces and tabs at the start of the line that `location` is on.
    static func indentation(of string: NSString, at location: Int) -> String {
        let lineStart = string.lineRange(for: NSRange(location: min(location, string.length), length: 0)).location
        var end = lineStart
        while end < min(location, string.length) {
            let character = string.substring(with: NSRange(location: end, length: 1))
            guard character == " " || character == "\t" else { break }
            end += 1
        }
        return string.substring(with: NSRange(location: lineStart, length: end - lineStart))
    }

    private static func character(in string: NSString, at index: Int) -> String? {
        guard index >= 0, index < string.length else { return nil }
        return string.substring(with: NSRange(location: index, length: 1))
    }

    private static func isWhitespace(_ character: String) -> Bool {
        character.unicodeScalars.allSatisfy(CharacterSet.whitespacesAndNewlines.contains)
    }

    private static func isWordCharacter(_ character: String) -> Bool {
        character.unicodeScalars.allSatisfy(CharacterSet.alphanumerics.contains)
    }
}
