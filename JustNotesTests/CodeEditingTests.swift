import Foundation
import Testing
@testable import JustNotes

struct CodeEditingTests {
    /// Types `typed` at the `|` in `text` (or over the selection between `[` `]`) and
    /// returns the result with `|` at the cursor, or nil when the text view types as usual.
    private func type(_ typed: String, in marked: String) -> String? {
        var text = marked
        var range: NSRange
        if let open = text.range(of: "«"), let close = text.range(of: "»") {
            let start = (String(text[..<open.lowerBound]) as NSString).length
            let selected = (String(text[open.upperBound..<close.lowerBound]) as NSString).length
            text = text.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
            range = NSRange(location: start, length: selected)
        } else {
            let cursor = text.range(of: "|")!
            range = NSRange(location: (String(text[..<cursor.lowerBound]) as NSString).length, length: 0)
            text.removeSubrange(cursor)
        }
        if typed == "⌫" {
            range = range.length > 0 ? range : NSRange(location: range.location - 1, length: 1)
        }
        guard let edit = CodeEditing.edit(in: text, range: range, replacement: typed == "⌫" ? "" : typed) else {
            return nil
        }
        let result = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        if edit.selection.length > 0 {
            return result.replacingCharacters(in: edit.selection, with: "«" + result.substring(with: edit.selection) + "»")
        }
        return result.replacingCharacters(in: NSRange(location: edit.selection.location, length: 0), with: "|")
    }

    @Test(arguments: ["{": "{|}", "[": "[|]", "(": "(|)", "<": "<|>", "\"": "\"|\"", "'": "'|'"])
    func openerAddsItsCloser(opener: String, expected: String) {
        #expect(type(opener, in: "|") == expected)
    }

    @Test func pairsBeforeASpaceOrCloser() {
        #expect(type("(", in: "f| x") == "f(|) x")
        #expect(type("[", in: "a(|)") == "a([|])")
    }

    @Test func noPairRightBeforeAWord() {
        #expect(type("(", in: "|word") == nil)
    }

    @Test func quotesDontPairAfterALetter() {
        #expect(type("'", in: "don|") == nil)
        #expect(type("\"", in: "= |") == "= \"|\"")
    }

    @Test func lessThanDoesntPairAfterASpace() {
        #expect(type("<", in: "a |") == nil)
        #expect(type("<", in: "List|") == "List<|>")
    }

    @Test func closerStepsOverTheSameCloser() {
        #expect(type(")", in: "f(|)") == "f()|")
        #expect(type("\"", in: "\"abc|\"") == "\"abc\"|")
        #expect(type("}", in: "|") == nil)
    }

    @Test func selectionIsWrapped() {
        #expect(type("(", in: "«a + b»") == "(«a + b»)")
        #expect(type("\"", in: "say «hi»") == "say \"«hi»\"")
    }

    @Test func backspaceDeletesAnEmptyPair() {
        #expect(type("⌫", in: "f(|)") == "f|")
        #expect(type("⌫", in: "f(x|)") == nil)
    }

    @Test func returnBetweenBracesOpensAnIndentedLine() {
        #expect(type("\n", in: "if x {|}") == "if x {\n    |\n}")
        #expect(type("\n", in: "    if x {|}") == "    if x {\n        |\n    }")
    }

    @Test func returnAfterAnOpenerIndents() {
        #expect(type("\n", in: "list = [|") == "list = [\n    |")
    }

    @Test func returnKeepsTheIndentation() {
        #expect(type("\n", in: "  a = 1|") == "  a = 1\n  |")
        #expect(type("\n", in: "a = 1|") == nil)
    }

    @Test func tabInsertsSpaces() {
        #expect(type("\t", in: "|x") == "    |x")
    }

    @Test func otherTypingIsLeftAlone() {
        #expect(type("a", in: "|") == nil)
        #expect(type("pasted", in: "|") == nil)
    }
}
