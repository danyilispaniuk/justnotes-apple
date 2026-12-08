import Foundation

/// Splits text into pieces small enough for the on-device model's context window.
/// Splits between lines when it can, then between words, and only cuts a word as a last resort.
nonisolated enum TextChunker {
    static func chunks(_ text: String, maxCharacters: Int) -> [String] {
        precondition(maxCharacters > 0)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > maxCharacters else { return text.isEmpty ? [] : [text] }

        var chunks: [String] = []
        var current = ""

        func flush() {
            let piece = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { chunks.append(piece) }
            current = ""
        }

        for line in text.components(separatedBy: "\n") {
            if current.count + line.count + 1 <= maxCharacters {
                current += current.isEmpty ? line : "\n" + line
                continue
            }
            flush()
            if line.count <= maxCharacters {
                current = line
            } else {
                // One very long line: split it between words.
                for piece in splitLongLine(line, maxCharacters: maxCharacters) {
                    flush()
                    current = piece
                }
            }
        }
        flush()
        return chunks
    }

    private static func splitLongLine(_ line: String, maxCharacters: Int) -> [String] {
        var pieces: [String] = []
        var rest = Substring(line)
        while rest.count > maxCharacters {
            let limit = rest.index(rest.startIndex, offsetBy: maxCharacters)
            // Cut at the limit if a space follows it, else at the last space before it,
            // else (one very long word) at the limit.
            let cut = rest[limit].isWhitespace ? limit : (rest[..<limit].lastIndex(where: \.isWhitespace) ?? limit)
            let piece = rest[..<cut]
            pieces.append(String(piece.isEmpty ? rest[..<limit] : piece))
            rest = rest[(piece.isEmpty ? limit : cut)...].drop(while: \.isWhitespace)
        }
        if !rest.isEmpty { pieces.append(String(rest)) }
        return pieces
    }
}

/// The steps of a summary, kept apart from the model so they can be unit-tested
/// with a fake. A short note takes one request. A long one is summarized in parts,
/// then the part summaries are combined ("map-reduce").
struct SummaryPipeline {
    /// Sends one prompt with the given instructions to the model, in a new session.
    typealias Respond = (_ instructions: String, _ prompt: String) async throws -> String

    static let noteInstructions = """
        Summarize the user's note in one to three short sentences. \
        Write in the same language as the note. Reply with the summary only.
        """
    static let partInstructions = """
        This is one part of a longer note. Summarize it in one or two short sentences. \
        Write in the same language as the text. Reply with the summary only.
        """
    static let combineInstructions = """
        These are summaries of consecutive parts of one note. Combine them into one summary \
        of one to three short sentences. Write in the same language. Reply with the summary only.
        """

    /// Characters per request to start with. Lowered automatically when the model says
    /// a request was too long (languages differ in how many characters fit in a token).
    static let defaultChunkSize = 6000
    static let minimumChunkSize = 750
    private static let maxCombineRounds = 4

    let respond: Respond
    /// Whether an error means the prompt didn't fit in the context window.
    let isTooLong: (Error) -> Bool
    /// Reports "part `done` of `total`" while a long note is summarized in parts.
    var progress: (_ done: Int, _ total: Int) -> Void = { _, _ in }

    func summarize(title: String, text: String, chunkSize: Int = defaultChunkSize) async throws -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = title.isEmpty ? text : "Title: \(title)\n\n\(text)"
        guard !note.isEmpty else { throw SummaryError.emptyNote }

        do {
            let chunks = TextChunker.chunks(note, maxCharacters: chunkSize)
            if chunks.count == 1 {
                return try await respond(Self.noteInstructions, chunks[0])
            }
            var parts: [String] = []
            for (index, chunk) in chunks.enumerated() {
                try Task.checkCancellation()
                progress(index + 1, chunks.count)
                parts.append(try await respond(Self.partInstructions, chunk))
            }
            return try await combine(parts, chunkSize: chunkSize)
        } catch let error where isTooLong(error) && chunkSize / 2 >= Self.minimumChunkSize {
            return try await summarize(title: title, text: text, chunkSize: chunkSize / 2)
        } catch let error where isTooLong(error) {
            throw SummaryError.tooLong
        }
    }

    /// Combines part summaries into one. If they're still too long together, combines
    /// them in groups first, a few rounds at most.
    private func combine(_ parts: [String], chunkSize: Int, round: Int = 1) async throws -> String {
        try Task.checkCancellation()
        let groups = TextChunker.chunks(parts.joined(separator: "\n\n"), maxCharacters: chunkSize)
        if groups.count <= 1 || round >= Self.maxCombineRounds {
            return try await respond(Self.combineInstructions, groups.first ?? "")
        }
        var combined: [String] = []
        for group in groups {
            try Task.checkCancellation()
            combined.append(try await respond(Self.combineInstructions, group))
        }
        return try await combine(combined, chunkSize: chunkSize, round: round + 1)
    }
}

enum SummaryError: LocalizedError, Equatable {
    case emptyNote
    case unavailable(SummaryAvailability)
    case tooLong
    case unsupportedLanguage
    case refused
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .emptyNote:
            "There's nothing to summarize yet."
        case .unavailable(let availability):
            availability.message
        case .tooLong:
            "This note is too long to summarize."
        case .unsupportedLanguage:
            "Apple Intelligence doesn't support this note's language yet."
        case .refused:
            "Apple Intelligence couldn't summarize this note."
        case .failed(let message):
            message
        }
    }
}

enum SummaryAvailability: Equatable {
    case available
    /// The device can do it, but Apple Intelligence is turned off in Settings.
    case notEnabled
    /// Apple Intelligence is on, but the model is still downloading.
    case notReady
    /// Older OS, or a device without Apple Intelligence: the Summarize button is hidden.
    case unsupported

    var message: String {
        switch self {
        case .available:
            "Apple Intelligence is ready."
        case .notEnabled:
            "Turn on Apple Intelligence in Settings to summarize notes."
        case .notReady:
            "Apple Intelligence is still getting ready. Try again in a few minutes."
        case .unsupported:
            "Summaries need a device with Apple Intelligence."
        }
    }
}
