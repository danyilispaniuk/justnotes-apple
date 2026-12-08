import Foundation

/// Something placed between a note's text parts.
nonisolated enum NoteAttachment: Codable, Equatable, Sendable {
    /// A PencilKit drawing (`PKDrawing.dataRepresentation()`), never an empty one.
    case drawing(Data)
    /// A photo as JPEG data, already scaled down (`PhotoStorage.prepared`).
    case photo(Data)
    /// A code snippet, edited in a monospaced field with auto-closing brackets.
    case code(String)

    var drawing: Data? {
        if case .drawing(let data) = self { data } else { nil }
    }

    var photo: Data? {
        if case .photo(let data) = self { data } else { nil }
    }

    var code: String? {
        if case .code(let text) = self { text } else { nil }
    }

    /// For messages such as "Delete this photo?".
    var kindName: String {
        switch self {
        case .drawing: "drawing"
        case .photo: "photo"
        case .code: "code snippet"
        }
    }
}

/// A note's body: text with drawings, photos and code snippets between it, top to bottom,
/// in any order, like Apple Notes.
///
/// Always one more text than attachments: `texts[0]`, `attachments[0]`, `texts[1]`, …,
/// `texts[n]`. A text may be empty, so there's always a place to type above, between and
/// below the attachments. A note without attachments is just `texts[0]`.
nonisolated struct NoteContent: Codable, Equatable, Sendable {
    /// A place in the text to insert at: a text part and a UTF-16 offset in it (what
    /// `UITextView` / `NSTextView` report as the cursor).
    struct Position: Equatable, Sendable {
        var textIndex: Int
        var offset: Int
    }

    /// The text parts. Edit them in place; their count only changes with the attachments.
    var texts: [String]
    /// The drawings, photos and code snippets. Edit a snippet in place; add, remove and
    /// move attachments with the methods below, which keep the texts around them right.
    var attachments: [NoteAttachment]

    init(text: String = "", drawing: Data? = nil) {
        if let drawing {
            self.init(texts: [text, ""], attachments: [.drawing(drawing)])
        } else {
            self.init(texts: [text], attachments: [])
        }
    }

    /// Repairs a wrong number of texts: missing ones are added empty, extra ones are
    /// joined to the last, so no text is lost.
    init(texts: [String], attachments: [NoteAttachment]) {
        var texts = texts
        while texts.count < attachments.count + 1 {
            texts.append("")
        }
        while texts.count > attachments.count + 1 {
            let extra = texts.removeLast()
            texts[texts.count - 1] = Self.join(texts[texts.count - 1], extra)
        }
        self.texts = texts
        self.attachments = attachments
    }

    init(texts: [String], drawings: [Data]) {
        self.init(texts: texts, attachments: drawings.map(NoteAttachment.drawing))
    }

    // MARK: Reading

    var drawings: [Data] { attachments.compactMap(\.drawing) }
    var photos: [Data] { attachments.compactMap(\.photo) }
    var hasDrawings: Bool { attachments.contains { $0.drawing != nil } }
    var hasAttachments: Bool { !attachments.isEmpty }

    /// All the text, for search, cards, summaries and file names: the non-blank text parts
    /// and code snippets, in order, separated by a blank line. Without attachments,
    /// exactly the one text.
    var plainText: String {
        guard hasAttachments else { return texts[0] }
        var parts: [String] = []
        for (index, text) in texts.enumerated() {
            parts.append(text)
            if index < attachments.count, let code = attachments[index].code {
                parts.append(code)
            }
        }
        return parts
            .filter { !Self.isBlank($0) }
            .joined(separator: "\n\n")
    }

    /// Only whitespace, and nothing but empty code snippets.
    var isBlank: Bool {
        texts.allSatisfy(Self.isBlank) && attachments.allSatisfy { $0.code.map(Self.isBlank) ?? false }
    }

    /// The first drawing or photo, for the card.
    var firstPicture: NoteAttachment? {
        attachments.first { $0.code == nil }
    }

    // MARK: Changing attachments

    /// Inserts `attachment` at `position`: the text part is split there, its first half
    /// stays above and the rest goes below. A line break right at the split is dropped, so
    /// putting the cursor on an empty line puts the attachment there. Without a position,
    /// it goes at the end. Returns the attachment's index.
    @discardableResult
    mutating func insert(_ attachment: NoteAttachment, at position: Position?) -> Int {
        guard let position, texts.indices.contains(position.textIndex) else {
            append(attachment)
            return attachments.count - 1
        }
        let index = position.textIndex
        let text = texts[index] as NSString
        let offset = min(max(position.offset, 0), text.length)
        var above = text.substring(to: offset)
        var below = text.substring(from: offset)
        if above.hasSuffix("\n") { above.removeLast() }
        if below.hasPrefix("\n") { below.removeFirst() }

        texts[index] = above
        texts.insert(below, at: index + 1)
        attachments.insert(attachment, at: index)
        return index
    }

    /// Adds an attachment at the end, with an empty text below it to keep typing.
    mutating func append(_ attachment: NoteAttachment) {
        attachments.append(attachment)
        texts.append("")
    }

    /// Replaces an attachment, or removes it when `attachment` is nil.
    mutating func replaceAttachment(at index: Int, with attachment: NoteAttachment?) {
        guard attachments.indices.contains(index) else { return }
        if let attachment {
            attachments[index] = attachment
        } else {
            removeAttachment(at: index)
        }
    }

    /// Removes an attachment and joins the texts above and below it.
    mutating func removeAttachment(at index: Int) {
        guard attachments.indices.contains(index) else { return }
        attachments.remove(at: index)
        let below = texts.remove(at: index + 1)
        texts[index] = Self.join(texts[index], below)
    }

    /// Whether `moveAttachment(at:by:)` can move it that way.
    func canMoveAttachment(at index: Int, by step: Int) -> Bool {
        attachments.indices.contains(index) && attachments.indices.contains(index + step)
    }

    /// Swaps an attachment with the one above (`step` -1) or below (+1); the text parts
    /// stay where they are. Returns the attachment's new index.
    @discardableResult
    mutating func moveAttachment(at index: Int, by step: Int) -> Int {
        guard canMoveAttachment(at: index, by: step) else { return index }
        attachments.swapAt(index, index + step)
        return index + step
    }

    /// Puts `text` and a blank line above everything (Insert at Top from the summary).
    mutating func insertAtTop(_ text: String) {
        texts[0] = texts[0].isEmpty ? text : text + "\n\n" + texts[0]
    }

    // MARK: Drawings (phase 9 names; indices count all attachments)

    mutating func appendDrawing(_ drawing: Data) {
        append(.drawing(drawing))
    }

    /// Replaces a drawing, or removes it when `drawing` is nil (a cleared drawing).
    mutating func replaceDrawing(at index: Int, with drawing: Data?) {
        replaceAttachment(at: index, with: drawing.map(NoteAttachment.drawing))
    }

    mutating func removeDrawing(at index: Int) {
        removeAttachment(at: index)
    }

    // MARK: Storage

    /// Binary property list, so drawings and photos are stored as raw bytes (not base64).
    func encoded() -> Data? {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try? encoder.encode(self)
    }

    static func decoded(from data: Data) -> NoteContent? {
        try? PropertyListDecoder().decode(NoteContent.self, from: data)
    }

    /// `drawings` is how phase 9 stored a note (drawings only); it's still read.
    private enum CodingKeys: String, CodingKey { case texts, attachments, drawings }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let texts = try container.decode([String].self, forKey: .texts)
        if let attachments = try container.decodeIfPresent([NoteAttachment].self, forKey: .attachments) {
            self.init(texts: texts, attachments: attachments)
        } else {
            self.init(texts: texts, drawings: try container.decodeIfPresent([Data].self, forKey: .drawings) ?? [])
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(texts, forKey: .texts)
        try container.encode(attachments, forKey: .attachments)
    }

    // MARK: Helpers

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Two texts as one: a blank one is dropped, otherwise they go on separate lines.
    private static func join(_ above: String, _ below: String) -> String {
        if isBlank(below) { return above }
        if isBlank(above) { return below }
        return above.hasSuffix("\n") ? above + below : above + "\n" + below
    }
}
