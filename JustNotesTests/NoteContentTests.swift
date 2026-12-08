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

    // MARK: Photos and code, in any order, at the cursor

    private let photo = Data([9])

    @Test func insertAtTheCursorSplitsTheText() {
        var content = NoteContent(text: "Before after")
        let index = content.insert(.photo(photo), at: .init(textIndex: 0, offset: 7))

        #expect(index == 0)
        #expect(content.texts == ["Before ", "after"])
        #expect(content.attachments == [.photo(photo)])
    }

    @Test func insertOnAnEmptyLineDropsTheLineBreaks() {
        var content = NoteContent(text: "Above\n\nBelow")
        content.insert(.code("x = 1"), at: .init(textIndex: 0, offset: 6))

        #expect(content.texts == ["Above", "Below"])
    }

    @Test func insertBetweenAttachmentsKeepsTheOrder() {
        var content = NoteContent(text: "Top")
        content.append(.drawing(first))
        content.append(.photo(photo))
        // The cursor in the empty text between the drawing and the photo.
        content.insert(.code("let a = 1"), at: .init(textIndex: 1, offset: 0))

        #expect(content.attachments == [.drawing(first), .code("let a = 1"), .photo(photo)])
        #expect(content.texts.count == 4)
    }

    @Test func insertWithoutAPositionGoesAtTheEnd() {
        var content = NoteContent(text: "Top")
        let index = content.insert(.photo(photo), at: nil)
        #expect(index == 0)
        #expect(content.texts == ["Top", ""])
    }

    @Test func outOfRangeOffsetIsClamped() {
        var content = NoteContent(text: "ab")
        content.insert(.photo(photo), at: .init(textIndex: 0, offset: 99))
        #expect(content.texts == ["ab", ""])
    }

    @Test func moveSwapsAttachmentsAndKeepsTheText() {
        var content = NoteContent(text: "Top")
        content.append(.drawing(first))
        content.texts[1] = "Middle"
        content.append(.photo(photo))

        #expect(!content.canMoveAttachment(at: 0, by: -1))
        #expect(content.moveAttachment(at: 1, by: -1) == 0)
        #expect(content.attachments == [.photo(photo), .drawing(first)])
        #expect(content.texts == ["Top", "Middle", ""])
    }

    @Test func codeIsPartOfThePlainText() {
        var content = NoteContent(text: "Intro")
        content.append(.code("print(1)"))
        content.append(.photo(photo))
        content.texts[2] = "End"
        #expect(content.plainText == "Intro\n\nprint(1)\n\nEnd")
    }

    @Test func emptyCodeIsBlankButAPhotoIsNot() {
        var content = NoteContent()
        content.append(.code("  "))
        #expect(content.isBlank)
        content.append(.photo(photo))
        #expect(!content.isBlank)
    }

    @Test func firstPictureSkipsCode() {
        var content = NoteContent()
        content.append(.code("x"))
        content.append(.photo(photo))
        content.append(.drawing(first))
        #expect(content.firstPicture == .photo(photo))
    }

    @Test func mixedContentSurvivesEncoding() throws {
        var content = NoteContent(text: "Top")
        content.append(.code("{ }"))
        content.append(.photo(photo))
        content.append(.drawing(first))
        let data = try #require(content.encoded())
        #expect(NoteContent.decoded(from: data) == content)
    }

    /// Phase 9 stored `texts` and `drawings`.
    @Test func phase9ContentIsStillRead() throws {
        struct Phase9: Codable { var texts: [String]; var drawings: [Data] }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(Phase9(texts: ["a", "b"], drawings: [first]))

        #expect(NoteContent.decoded(from: data) == NoteContent(texts: ["a", "b"], attachments: [.drawing(first)]))
    }
}
