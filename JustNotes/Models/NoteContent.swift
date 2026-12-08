import Foundation

/// A note's body: text with drawings between it, top to bottom, like Apple Notes.
///
/// Always one more text than drawings: `texts[0]`, `drawings[0]`, `texts[1]`, `drawings[1]`, …,
/// `texts[n]`. A text may be empty, so there's always a place to type above, between and
/// below the drawings. A note without drawings is just `texts[0]`.
nonisolated struct NoteContent: Codable, Equatable, Sendable {
    /// The text parts. Edit them in place; their count only changes with the drawings.
    var texts: [String]
    /// The PencilKit drawings (`PKDrawing.dataRepresentation()`), never empty ones.
    private(set) var drawings: [Data]

    init(text: String = "", drawing: Data? = nil) {
        if let drawing {
            self.init(texts: [text, ""], drawings: [drawing])
        } else {
            self.init(texts: [text], drawings: [])
        }
    }

    /// Repairs a wrong number of texts: missing ones are added empty, extra ones are
    /// joined to the last, so no text is lost.
    init(texts: [String], drawings: [Data]) {
        var texts = texts
        while texts.count < drawings.count + 1 {
            texts.append("")
        }
        while texts.count > drawings.count + 1 {
            let extra = texts.removeLast()
            texts[texts.count - 1] = Self.join(texts[texts.count - 1], extra)
        }
        self.texts = texts
        self.drawings = drawings
    }

    // MARK: Reading

    /// All the text, for search, cards, summaries and file names: the non-blank parts
    /// separated by a blank line. Without drawings, exactly the one text.
    var plainText: String {
        guard !drawings.isEmpty else { return texts[0] }
        return texts
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n\n")
    }

    var hasDrawings: Bool { !drawings.isEmpty }

    /// No drawings and only whitespace.
    var isBlank: Bool {
        drawings.isEmpty && texts.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    // MARK: Changing drawings

    /// Adds a drawing at the end, with an empty text below it to keep typing.
    mutating func appendDrawing(_ drawing: Data) {
        drawings.append(drawing)
        texts.append("")
    }

    /// Replaces a drawing, or removes it when `drawing` is nil (a cleared drawing).
    mutating func replaceDrawing(at index: Int, with drawing: Data?) {
        guard drawings.indices.contains(index) else { return }
        if let drawing {
            drawings[index] = drawing
        } else {
            removeDrawing(at: index)
        }
    }

    /// Removes a drawing and joins the texts above and below it.
    mutating func removeDrawing(at index: Int) {
        guard drawings.indices.contains(index) else { return }
        drawings.remove(at: index)
        let below = texts.remove(at: index + 1)
        texts[index] = Self.join(texts[index], below)
    }

    /// Puts `text` and a blank line above everything (Insert at Top from the summary).
    mutating func insertAtTop(_ text: String) {
        texts[0] = texts[0].isEmpty ? text : text + "\n\n" + texts[0]
    }

    // MARK: Storage

    /// Binary property list, so drawings are stored as raw bytes (not base64).
    func encoded() -> Data? {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try? encoder.encode(self)
    }

    static func decoded(from data: Data) -> NoteContent? {
        try? PropertyListDecoder().decode(NoteContent.self, from: data)
    }

    private enum CodingKeys: String, CodingKey { case texts, drawings }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(texts: try container.decode([String].self, forKey: .texts),
                  drawings: try container.decode([Data].self, forKey: .drawings))
    }

    // MARK: Helpers

    /// Two texts as one: a blank one is dropped, otherwise they go on separate lines.
    private static func join(_ above: String, _ below: String) -> String {
        if below.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return above }
        if above.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return below }
        return above.hasSuffix("\n") ? above + below : above + "\n" + below
    }
}
