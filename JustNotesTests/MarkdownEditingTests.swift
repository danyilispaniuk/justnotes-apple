import Foundation
import Testing
@testable import JustNotes

/// Texts are written with the cursor as `|` or the selection between `«` and `»`.
struct MarkdownEditingTests {
    private func parse(_ marked: String) -> (String, NSRange) {
        var text = marked
        if let open = text.range(of: "«"), let close = text.range(of: "»") {
            let start = (String(text[..<open.lowerBound]) as NSString).length
            let length = (String(text[open.upperBound..<close.lowerBound]) as NSString).length
            text = text.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
            return (text, NSRange(location: start, length: length))
        }
        let cursor = text.range(of: "|")!
        let location = (String(text[..<cursor.lowerBound]) as NSString).length
        text.removeSubrange(cursor)
        return (text, NSRange(location: location, length: 0))
    }

    private func show(_ edit: CodeEdit, on text: String) -> String {
        let result = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        if edit.selection.length > 0 {
            return result.replacingCharacters(in: edit.selection, with: "«" + result.substring(with: edit.selection) + "»")
        }
        return result.replacingCharacters(in: NSRange(location: edit.selection.location, length: 0), with: "|")
    }

    private func apply(_ action: FormatAction, to marked: String) -> String {
        let (text, selection) = parse(marked)
        return show(MarkdownEditing.edit(for: action, in: text, selection: selection), on: text)
    }

    private func pressReturn(in marked: String) -> String? {
        let (text, selection) = parse(marked)
        return MarkdownEditing.newLine(in: text, range: selection).map { show($0, on: text) }
    }

    // MARK: Headings

    @Test(arguments: 1...6)
    func headingLevels(level: Int) {
        let marks = String(repeating: "#", count: level)
        #expect(apply(.heading(level), to: "Pla|n") == "\(marks) Pla|n")
    }

    @Test func headingReplacesAnotherLevelAndAListMark() {
        #expect(apply(.heading(2), to: "# Pla|n") == "## Pla|n")
        #expect(apply(.heading(1), to: "- ite|m") == "# ite|m")
    }

    @Test func sameHeadingAgainGoesBackToNormalText() {
        #expect(apply(.heading(3), to: "### Pla|n") == "Pla|n")
        #expect(apply(.heading(nil), to: "## Pla|n") == "Pla|n")
    }

    @Test func headingChangesOnlyTheCursorsLine() {
        #expect(apply(.heading(1), to: "one\ntw|o\nthree") == "one\n# tw|o\nthree")
    }

    // MARK: Lists

    @Test func bulletListOverSelectedLines() {
        #expect(apply(.bulletList, to: "«a\nb\n\nc»") == "«- a\n- b\n\n- c»")
    }

    @Test func numberedListCountsTheItems() {
        #expect(apply(.numberedList, to: "«a\nb\nc»") == "«1. a\n2. b\n3. c»")
    }

    @Test func listAgainRemovesTheMarks() {
        #expect(apply(.bulletList, to: "«- a\n- b»") == "«a\nb»")
        #expect(apply(.numberedList, to: "1. it|em") == "it|em")
    }

    @Test func otherListKindReplacesTheMarks() {
        #expect(apply(.numberedList, to: "«- a\n- b»") == "«1. a\n2. b»")
    }

    @Test func emptyLineStartsAList() {
        #expect(apply(.bulletList, to: "|") == "- |")
    }

    // MARK: Underline and strikethrough

    @Test func selectionIsWrapped() {
        #expect(apply(.underline, to: "a «word» b") == "a <u>«word»</u> b")
        #expect(apply(.strikethrough, to: "a «word» b") == "a ~~«word»~~ b")
    }

    @Test func wrappedSelectionIsUnwrapped() {
        #expect(apply(.strikethrough, to: "a ~~«word»~~ b") == "a «word» b")
        #expect(apply(.underline, to: "a «<u>word</u>» b") == "a «word» b")
    }

    @Test func cursorGetsAnEmptyPairThatCanBeRemoved() {
        #expect(apply(.strikethrough, to: "a |") == "a ~~|~~")
        #expect(apply(.strikethrough, to: "a ~~|~~") == "a |")
    }

    // MARK: Return in lists

    @Test func returnContinuesABulletList() {
        #expect(pressReturn(in: "- milk|") == "- milk\n- |")
        #expect(pressReturn(in: "  * milk|") == "  * milk\n  * |")
    }

    @Test func returnNumbersTheNextItem() {
        #expect(pressReturn(in: "9. milk|") == "9. milk\n10. |")
        #expect(pressReturn(in: "1) milk|") == "1) milk\n2) |")
    }

    @Test func returnOnAnEmptyItemEndsTheList() {
        #expect(pressReturn(in: "- milk\n- |") == "- milk\n|")
    }

    @Test func returnOutsideAListTypesAsUsual() {
        #expect(pressReturn(in: "milk|") == nil)
        #expect(pressReturn(in: "# Heading|") == nil)
    }
}

struct MarkdownStylingTests {
    private func styles(in text: String) -> [String: MarkdownStyling.Style] {
        var result: [String: MarkdownStyling.Style] = [:]
        for run in MarkdownStyling.runs(in: text) where run.style != .marker {
            result[(text as NSString).substring(with: run.range)] = run.style
        }
        return result
    }

    private func markers(in text: String) -> [String] {
        MarkdownStyling.runs(in: text)
            .filter { $0.style == .marker }
            .map { (text as NSString).substring(with: $0.range) }
    }

    @Test func headingCoversTheLineWithoutItsLineBreak() {
        #expect(styles(in: "## Plan\nbody")["## Plan"] == .heading(2))
        #expect(markers(in: "## Plan") == ["## "])
    }

    @Test func sevenHashesIsNotAHeading() {
        #expect(styles(in: "####### x").isEmpty)
        #expect(styles(in: "#hashtag").isEmpty)
    }

    @Test func listMarksAreFound() {
        let found = styles(in: "- a\n  2. b\nc")
        #expect(found["- "] == .listMarker)
        #expect(found["2. "] == .listMarker)
    }

    @Test func strikethroughAndUnderline() {
        let text = "a ~~gone~~ and <u>key</u>"
        #expect(styles(in: text)["gone"] == .strikethrough)
        #expect(styles(in: text)["key"] == .underline)
        #expect(markers(in: text) == ["~~", "~~", "<u>", "</u>"])
    }

    @Test func marksDontSpanLines() {
        #expect(styles(in: "~~a\nb~~").isEmpty)
        #expect(styles(in: "~~ spaced ~~").isEmpty)
    }

    @Test func plainLineRemovesTheMarks() {
        #expect(MarkdownStyling.plainLine("# Trip ~~old~~ <u>plan</u>") == "Trip old plan")
        #expect(MarkdownStyling.plainLine("  1. Buy milk") == "Buy milk")
    }

    @Test func cardTextHasNoMarks() {
        let card = String(MarkdownStyling.cardText("# Trip\n- tickets\n2. ~~hotel~~ <u>bus</u>").characters)
        #expect(card == "Trip\n• tickets\n2. hotel bus")
    }
}

struct HighlightTests {
    private func apply(_ color: HighlightColor?, to marked: String) -> String {
        var text = marked
        var selection: NSRange
        if let open = text.range(of: "«"), let close = text.range(of: "»") {
            let start = (String(text[..<open.lowerBound]) as NSString).length
            let length = (String(text[open.upperBound..<close.lowerBound]) as NSString).length
            text = text.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
            selection = NSRange(location: start, length: length)
        } else {
            let cursor = text.range(of: "|")!
            selection = NSRange(location: (String(text[..<cursor.lowerBound]) as NSString).length, length: 0)
            text.removeSubrange(cursor)
        }
        let edit = MarkdownEditing.edit(for: .highlight(color), in: text, selection: selection)
        let result = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        if edit.selection.length > 0 {
            return result.replacingCharacters(in: edit.selection, with: "«" + result.substring(with: edit.selection) + "»")
        }
        return result.replacingCharacters(in: NSRange(location: edit.selection.location, length: 0), with: "|")
    }

    @Test func yellowUsesEqualsMarks() {
        #expect(apply(.yellow, to: "a «word» b") == "a ==«word»== b")
    }

    @Test func otherColorsUseMarkTags() {
        #expect(apply(.green, to: "«word»") == "<mark style=\"background: palegreen\">«word»</mark>")
    }

    @Test func anotherColorReplacesTheHighlight() {
        #expect(apply(.blue, to: "==«word»==") == "<mark style=\"background: lightskyblue\">«word»</mark>")
        #expect(apply(.yellow, to: "<mark style=\"background: plum\">«word»</mark>") == "==«word»==")
    }

    @Test func sameColorOrRemoveTakesTheHighlightOff() {
        #expect(apply(.yellow, to: "==«word»==") == "«word»")
        #expect(apply(nil, to: "<mark style=\"background: pink\">«word»</mark>") == "«word»")
        #expect(apply(nil, to: "«==word==»") == "«word»")
    }

    @Test func removeWithoutAHighlightChangesNothing() {
        #expect(apply(nil, to: "a «word» b") == "a «word» b")
    }

    @Test func cursorGetsAnEmptyHighlight() {
        #expect(apply(.yellow, to: "a |") == "a ==|==")
    }

    @Test func highlightsAreStyledWithTheirColor() {
        let text = "==sun== and <mark style=\"background: palegreen\">grass</mark> and <mark>plain</mark>"
        let found = MarkdownStyling.runs(in: text).filter { $0.style != .marker }
            .map { ((text as NSString).substring(with: $0.range), $0.style) }
        #expect(found.map(\.0) == ["sun", "grass", "plain"])
        #expect(found.map(\.1) == [.highlight(.yellow), .highlight(.green), .highlight(.yellow)])
    }

    @Test func unknownCSSColorIsYellow() {
        #expect(HighlightColor(cssName: "Tomato") == .yellow)
        #expect(HighlightColor(cssName: " PaleGreen ") == .green)
        #expect(HighlightColor(cssName: "blue") == .blue)
    }

    @Test func marksAreRemovedForCardsAndFileNames() {
        let line = "==Plan== for <mark style=\"background: plum\">Rome</mark>"
        #expect(MarkdownStyling.plainLine(line) == "Plan for Rome")
        #expect(String(MarkdownStyling.cardText(line).characters) == "Plan for Rome")
    }

    @Test func equalsInProseIsNotAHighlight() {
        #expect(MarkdownStyling.inlineSpans(in: "if a == b then c == d").isEmpty)
    }
}
