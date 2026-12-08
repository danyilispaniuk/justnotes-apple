import Foundation
import Testing
@testable import JustNotes

struct TextChunkerTests {
    @Test func shortTextIsOneChunk() {
        #expect(TextChunker.chunks("  Hello\nworld \n", maxCharacters: 100) == ["Hello\nworld"])
        #expect(TextChunker.chunks(" \n ", maxCharacters: 100) == [])
    }

    @Test func longTextSplitsBetweenLines() {
        let text = (1...6).map { "Line \($0)" }.joined(separator: "\n") // 6 lines of 6 characters

        let chunks = TextChunker.chunks(text, maxCharacters: 20)

        // Three lines plus two line breaks are exactly 20 characters.
        #expect(chunks == ["Line 1\nLine 2\nLine 3", "Line 4\nLine 5\nLine 6"])
    }

    @Test func longLineSplitsBetweenWords() {
        let chunks = TextChunker.chunks("one two three four five", maxCharacters: 10)

        #expect(chunks == ["one two", "three four", "five"])
        #expect(chunks.allSatisfy { $0.count <= 10 })
    }

    @Test func wordLongerThanTheLimitIsCut() {
        #expect(TextChunker.chunks("abcdefghij", maxCharacters: 4) == ["abcd", "efgh", "ij"])
    }

    @Test func noTextIsLost() {
        let text = (1...200).map { "Word\($0)" }.joined(separator: " ")
        let chunks = TextChunker.chunks(text, maxCharacters: 50)
        #expect(chunks.joined(separator: " ") == text)
    }
}

@MainActor
struct SummaryPipelineTests {
    struct TooLong: Error {}

    /// A fake model that records every request and answers with a short marker.
    final class FakeModel {
        var requests: [(instructions: String, prompt: String)] = []
        /// Prompts longer than this throw `TooLong`, like the real context window.
        var maxPrompt = Int.max

        func respond(_ instructions: String, _ prompt: String) async throws -> String {
            requests.append((instructions, prompt))
            if prompt.count > maxPrompt { throw TooLong() }
            return "summary \(requests.count)"
        }
    }

    private func pipeline(_ model: FakeModel) -> SummaryPipeline {
        SummaryPipeline(respond: model.respond, isTooLong: { $0 is TooLong })
    }

    @Test func shortNoteTakesOneRequestWithTheTitle() async throws {
        let model = FakeModel()

        let summary = try await pipeline(model).summarize(title: "Trip", text: "Pack the bags.")

        #expect(summary == "summary 1")
        #expect(model.requests.count == 1)
        #expect(model.requests[0].instructions == SummaryPipeline.noteInstructions)
        #expect(model.requests[0].prompt == "Title: Trip\n\nPack the bags.")
    }

    @Test func blankNoteThrows() async {
        await #expect(throws: SummaryError.emptyNote) {
            try await pipeline(FakeModel()).summarize(title: " ", text: "\n")
        }
    }

    @Test func longNoteIsSummarizedInPartsThenCombined() async throws {
        let model = FakeModel()
        let text = (1...10).map { "Paragraph \($0) " + String(repeating: "x", count: 80) }.joined(separator: "\n")
        var reported: [Int] = []
        var pipeline = pipeline(model)
        pipeline.progress = { done, _ in reported.append(done) }

        _ = try await pipeline.summarize(title: "", text: text, chunkSize: 300)

        let parts = model.requests.filter { $0.instructions == SummaryPipeline.partInstructions }
        #expect(parts.count > 1)
        #expect(parts.allSatisfy { $0.prompt.count <= 300 })
        #expect(model.requests.last?.instructions == SummaryPipeline.combineInstructions)
        #expect(reported == Array(1...parts.count))
    }

    @Test func tooLongRequestIsRetriedWithSmallerParts() async throws {
        let model = FakeModel()
        model.maxPrompt = 1000
        let text = String(repeating: "word ", count: 500) // 2,500 characters on one line

        _ = try await pipeline(model).summarize(title: "", text: text, chunkSize: 4000)

        // 4000 → 2000 still too long, then 1000 fits.
        #expect(model.requests.contains { $0.prompt.count > 1000 })
        #expect(model.requests.last?.instructions == SummaryPipeline.combineInstructions)
    }

    @Test func givesUpBelowTheMinimumSize() async {
        let model = FakeModel()
        model.maxPrompt = 10

        await #expect(throws: SummaryError.tooLong) {
            try await pipeline(model).summarize(title: "", text: String(repeating: "a ", count: 1000),
                                                chunkSize: SummaryPipeline.minimumChunkSize)
        }
    }
}
