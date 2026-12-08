import Foundation
import Testing
@testable import JustNotes

struct NoteContentTests {
    private let first = Data([1])
    private let second = Data([2])

    @Test func plainNoteIsOneText() {
        let content = NoteContent(text: "Milk\n")
        #expect(content.texts == ["Milk\n"])
        #expect(content.drawings.isEmpty)
        #expect(content.plainText == "Milk\n")
    }

    @Test func drawingHasATextBelowIt() {
        let content = NoteContent(text: "Above", drawing: first)
        #expect(content.texts == ["Above", ""])
        #expect(content.drawings == [first])
    }

    @Test func appendingDrawingsKeepsOneMoreTextThanDrawings() {
        var content = NoteContent(text: "Top")
        content.appendDrawing(first)
        content.texts[1] = "Under the first"
        content.appendDrawing(second)

        #expect(content.texts == ["Top", "Under the first", ""])
        #expect(content.drawings == [first, second])
    }

    @Test func plainTextJoinsTheNonBlankParts() {
        var content = NoteContent(text: "Top")
        content.appendDrawing(first)
        content.appendDrawing(second)
        content.texts[2] = "Bottom"

        #expect(content.plainText == "Top\n\nBottom")
    }

    @Test func removingADrawingJoinsTheTextsAroundIt() {
        var content = NoteContent(text: "Top")
        content.appendDrawing(first)
        content.texts[1] = "Middle"
        content.appendDrawing(second)
        content.texts[2] = "Bottom"

        content.removeDrawing(at: 1)

        #expect(content.drawings == [first])
        #expect(content.texts == ["Top", "Middle\nBottom"])
    }

    @Test func removingADrawingDropsABlankText() {
        var content = NoteContent(text: "Top", drawing: first)
        content.removeDrawing(at: 0)
        #expect(content == NoteContent(text: "Top"))
    }

    @Test func clearedDrawingIsRemoved() {
        var content = NoteContent(text: "Top", drawing: first)
        content.replaceDrawing(at: 0, with: second)
        #expect(content.drawings == [second])

        content.replaceDrawing(at: 0, with: nil)
        #expect(content.drawings.isEmpty)
        #expect(content.texts == ["Top"])
    }

    @Test func blankMeansNoDrawingsAndOnlyWhitespace() {
        #expect(NoteContent(text: " \n").isBlank)
        #expect(!NoteContent(text: "", drawing: first).isBlank)
        var content = NoteContent(text: "")
        content.appendDrawing(first)
        content.texts[1] = "x"
        content.removeDrawing(at: 0)
        #expect(!content.isBlank)
    }

    @Test func insertAtTopGoesAboveTheFirstText() {
        var content = NoteContent(text: "Body", drawing: first)
        content.insertAtTop("Summary")
        #expect(content.texts == ["Summary\n\nBody", ""])

        var empty = NoteContent()
        empty.insertAtTop("Summary")
        #expect(empty.texts == ["Summary"])
    }

    @Test func survivesEncoding() throws {
        var content = NoteContent(text: "Top", drawing: first)
        content.texts[1] = "Bottom"
        let data = try #require(content.encoded())
        #expect(NoteContent.decoded(from: data) == content)
    }

    @Test func wrongTextCountIsRepairedWithoutLosingText() {
        let tooFew = NoteContent(texts: [], drawings: [first])
        #expect(tooFew.texts == ["", ""])

        let tooMany = NoteContent(texts: ["a", "b", "c"], drawings: [])
        #expect(tooMany.texts == ["a\nb\nc"])
    }
}
