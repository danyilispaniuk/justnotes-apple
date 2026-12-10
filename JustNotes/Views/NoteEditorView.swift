import PhotosUI
import SwiftUI
import SwiftData
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Creates a new note (`note == nil`) or edits an existing one. Changes are saved
/// when leaving the screen or when the app goes to the background; there's no Save button.
///
/// The body is a `NoteContent`: text parts with drawings, photos and code snippets between
/// them in any order. **Insert** puts a new one where the cursor is (splitting the text
/// there), or at the end when no text was edited yet.
struct NoteEditorView: View {
    private enum Field: Hashable { case title }

    /// A text view to move the keyboard focus to.
    private enum FocusTarget: Equatable { case text(Int), code(Int) }

    /// The drawing open in `DrawingEditorView`: one already in the note, or a new one.
    private enum DrawingTarget: Equatable { case existing(Int), new }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var note: Note?
    @State private var title: String
    @State private var content: NoteContent
    /// Where **Insert** puts things: the cursor in a text part, or right after a code
    /// snippet being edited. nil: at the end.
    @State private var insertionPoint: NoteContent.Position?
    @State private var focusRequest: (target: FocusTarget, id: UUID)?
    /// The text part last edited and its selection, for the Format menu.
    @State private var textSelection: (index: Int, range: NSRange)?
    /// A Format command for one text part's view to make.
    @State private var formatRequest: (index: Int, request: NoteTextView.EditRequest)?
    /// A text part or code snippet has the keyboard focus (they aren't in `focusedField`).
    @State private var isEditingText = false
    @State private var isDrawing = false
    @State private var drawingTarget = DrawingTarget.new
    /// Where a new drawing goes, remembered when the drawing screen opens.
    @State private var newDrawingPosition: NoteContent.Position?
    /// The drawing being edited; `DrawingEditorView` writes it back on Done.
    @State private var drawingDraft: Data?
    @State private var isPickingPhotos = false
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var isAddingPhotos = false
    /// The index of the attachment waiting for the delete confirmation.
    @State private var attachmentToDelete: Int?
    @State private var noteToDelete: Note?
    @State private var isShowingSummary = false
    /// Hidden on devices and OS versions without Apple Intelligence.
    @State private var summaryAvailability = SummaryAvailability.unsupported
    @FocusState private var focusedField: Field?

    /// Called after the note is deleted. When nil (the iPhone stack), the editor dismisses itself.
    private let onDelete: (() -> Void)?

    init(note: Note?, onDelete: (() -> Void)? = nil) {
        _note = State(initialValue: note)
        _title = State(initialValue: note?.title ?? "")
        _content = State(initialValue: note?.content ?? NoteContent())
        self.onDelete = onDelete
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            titleField

            // The note field: text parts and attachments, one after another, scroll together
            // as one page, like Apple Notes. Each text part grows with its content instead of
            // scrolling on its own, and pictures keep the full page width.
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(content.texts.indices), id: \.self) { index in
                        noteTextField(index)
                        if index < content.attachments.count {
                            attachmentView(index)
                        }
                    }
                    if isAddingPhotos {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            // Tapping the empty space below the note puts the cursor in the last text.
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { requestFocus(.text(content.texts.count - 1)) }
            }

            if let note {
                Text("Edited \(note.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding()
        .navigationTitle(note == nil ? "New note" : "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                formatMenu
            }
            ToolbarItem(placement: .primaryAction) {
                insertMenu
            }
            if summaryAvailability != .unsupported {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isShowingSummary = true
                    } label: {
                        Label("Summarize", systemImage: "sparkles")
                    }
                    .disabled(isBlank)
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                }
            }
            if let note {
                ToolbarItem(placement: .primaryAction) {
                    Button(role: .destructive) {
                        noteToDelete = note
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .keyboardShortcut(.delete, modifiers: .command)
                }
            }
            if focusedField != nil || isEditingText {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: endEditing)
                }
            }
        }
        .deleteNoteConfirmation(for: $noteToDelete, perform: delete)
        #if os(iOS)
        .fullScreenCover(isPresented: $isDrawing, onDismiss: finishDrawing) {
            DrawingEditorView(drawingData: $drawingDraft)
        }
        #elseif os(visionOS)
        .sheet(isPresented: $isDrawing, onDismiss: finishDrawing) {
            DrawingEditorView(drawingData: $drawingDraft)
        }
        #endif
        .photosPicker(isPresented: $isPickingPhotos, selection: $pickedPhotos, maxSelectionCount: 10, matching: .images)
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            pickedPhotos = []
            addPhotos(items)
        }
        .confirmationDialog(deleteAttachmentTitle, isPresented: isConfirmingAttachmentDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let attachmentToDelete {
                    content.removeAttachment(at: attachmentToDelete)
                    insertionPoint = nil
                    save()
                }
                attachmentToDelete = nil
            }
        } message: {
            Text("The text around it stays.")
        }
        .sheet(isPresented: $isShowingSummary) {
            SummarySheet(title: title, text: content.plainText) { summary in
                content.insertAtTop(summary)
                insertionPoint = nil
            }
        }
        .onAppear {
            if note == nil { focusedField = .title }
            summaryAvailability = NoteSummarizer.availability
        }
        // Text parts are counted again when attachments come or go; an old selection could
        // point at the wrong part.
        .onChange(of: content.attachments.count) {
            textSelection = nil
            formatRequest = nil
        }
        .onDisappear(perform: save)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { save() }
        }
    }

    // MARK: Format

    /// Headings h1–h6, lists, underline and strikethrough for the text part being edited.
    /// The text stays Markdown; the text view styles it.
    private var formatMenu: some View {
        Menu {
            Menu {
                Button("Normal Text") { format(.heading(nil)) }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                ForEach(1...6, id: \.self) { level in
                    Button("Heading \(level)") { format(.heading(level)) }
                        .keyboardShortcut(KeyEquivalent(Character("\(level)")), modifiers: [.command, .option])
                }
            } label: {
                Label("Heading", systemImage: "textformat.size")
            }
            Button { format(.bulletList) } label: {
                Label("Bulleted List", systemImage: "list.bullet")
            }
            .keyboardShortcut("8", modifiers: [.command, .shift])
            Button { format(.numberedList) } label: {
                Label("Numbered List", systemImage: "list.number")
            }
            .keyboardShortcut("7", modifiers: [.command, .shift])
            Divider()
            Button { format(.underline) } label: {
                Label("Underline", systemImage: "underline")
            }
            .keyboardShortcut("u", modifiers: .command)
            Button { format(.strikethrough) } label: {
                Label("Strikethrough", systemImage: "strikethrough")
            }
            .keyboardShortcut("x", modifiers: [.command, .shift])
            Menu {
                ForEach(HighlightColor.allCases, id: \.self) { color in
                    Button { format(.highlight(color)) } label: {
                        Label(color.name, systemImage: "circle.fill")
                    }
                    .keyboardShortcut(color == .yellow ? KeyboardShortcut("h", modifiers: [.command, .shift]) : nil)
                }
                Divider()
                Button(role: .destructive) { format(.highlight(nil)) } label: {
                    Label("Remove Highlight", systemImage: "xmark")
                }
            } label: {
                Label("Highlight", systemImage: "highlighter")
            }
        } label: {
            Label("Format", systemImage: "textformat")
        }
        .disabled(textSelection == nil)
        .help("Headings, lists, underline, strikethrough and highlight")
    }

    /// Asks the text part last edited to make the command's edit at its selection.
    private func format(_ action: FormatAction) {
        guard let textSelection, content.texts.indices.contains(textSelection.index) else { return }
        let edit = MarkdownEditing.edit(for: action, in: content.texts[textSelection.index],
                                        selection: textSelection.range)
        formatRequest = (textSelection.index, NoteTextView.EditRequest(edit: edit))
    }

    // MARK: Insert

    private var insertMenu: some View {
        Menu {
            #if os(iOS) || os(visionOS)
            Button(action: addDrawing) {
                Label("Drawing", systemImage: "pencil.tip.crop.circle")
            }
            #endif
            Button {
                isPickingPhotos = true
            } label: {
                Label("Photo", systemImage: "photo")
            }
            Button(action: addCode) {
                Label("Code Snippet", systemImage: "chevron.left.forwardslash.chevron.right")
            }
        } label: {
            Label("Insert", systemImage: "plus.circle")
        }
        .help("Insert a drawing, photo or code snippet at the cursor")
    }

    private func addDrawing() {
        newDrawingPosition = insertionPoint
        endEditing()
        drawingTarget = .new
        drawingDraft = nil
        isDrawing = true
    }

    private func addCode() {
        let index = content.insert(.code(""), at: insertionPoint)
        insertionPoint = NoteContent.Position(textIndex: index + 1, offset: 0)
        requestFocus(.code(index))
        save()
    }

    /// Loads the picked photos (they may come from iCloud), scales them down off the main
    /// thread, and inserts them in the picked order at the cursor.
    private func addPhotos(_ items: [PhotosPickerItem]) {
        let start = insertionPoint
        endEditing()
        isAddingPhotos = true
        Task {
            var position = start
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                let photo = await Task.detached(priority: .userInitiated) {
                    PhotoStorage.prepared(from: data)
                }.value
                guard let photo else { continue }
                let index = content.insert(.photo(photo), at: position)
                position = NoteContent.Position(textIndex: index + 1, offset: 0)
            }
            insertionPoint = position
            isAddingPhotos = false
            save()
        }
    }

    // MARK: Fields

    @ViewBuilder
    private var titleField: some View {
        #if os(macOS)
        // A Mac TextField is a bordered one-line control where Return ends editing.
        // A TextEditor lets Return start a new line; a hidden copy of the title sets
        // its height, so the box grows with the text.
        Text(titleForSizing)
            .font(.title2.bold())
            .padding(.horizontal, 5) // the text view's own line padding
            .padding(.vertical, 2) // slack, so the last line is never clipped
            .frame(maxWidth: .infinity, alignment: .leading)
            .hidden()
            .overlay {
                TextEditor(text: $title)
                    .font(.title2.bold())
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(true)
                    .focused($focusedField, equals: .title)
            }
            .overlay(alignment: .topLeading) {
                if title.isEmpty {
                    Text("Title")
                        .font(.title2.bold())
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(focusedField == .title ? Color.accentColor : Color.secondary.opacity(0.25),
                                  lineWidth: focusedField == .title ? 2 : 1)
            }
            .animation(.easeOut(duration: 0.15), value: focusedField)
        #else
        TextField("Title", text: $title, axis: .vertical)
            .font(.title2.bold())
            .focused($focusedField, equals: .title)
        #endif
    }

    /// One text part, growing with its content. The first part has the "Note" placeholder;
    /// the last one, under an attachment, has "Text".
    private func noteTextField(_ index: Int) -> some View {
        let placeholder = index == 0 ? "Note" : (index == content.texts.count - 1 ? "Text" : "")
        return NoteTextView(
            text: textBinding(index),
            style: .prose,
            focusRequest: focusRequest?.target == .text(index) ? focusRequest?.id : nil,
            editRequest: formatRequest?.index == index ? formatRequest?.request : nil,
            onSelectionChange: { range in
                insertionPoint = NoteContent.Position(textIndex: index, offset: range.location)
                textSelection = (index, range)
            },
            onEditingChange: { isEditingText = $0 }
        )
        .overlay(alignment: .topLeading) {
            if content.texts.indices.contains(index), content.texts[index].isEmpty {
                Text(placeholder)
                    .foregroundStyle(.tertiary)
                    #if os(macOS)
                    .padding(.leading, 5) // NSTextView's line padding
                    #endif
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func attachmentView(_ index: Int) -> some View {
        switch content.attachments[index] {
        case .drawing(let data):
            drawingPicture(index, data: data)
        case .photo(let data):
            PhotoView(data: data)
                .contentShape(Rectangle())
                .contextMenu { attachmentActions(index) }
        case .code:
            codeSnippet(index)
        }
    }

    /// Tapping a drawing opens it for editing on iPhone and iPad; the Mac only shows it.
    private func drawingPicture(_ index: Int, data: Data) -> some View {
        // A tap gesture, not a Button: a Button took scroll drags as taps, so scrolling
        // past the drawing opened it (and the rest of the drag drew a line).
        DrawingPreview(data: data, maxHeight: nil, fillsPageWidth: true)
            .contentShape(Rectangle())
            #if os(iOS) || os(visionOS)
            .onTapGesture { openDrawing(index) }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Opens the drawing")
            .accessibilityAction { openDrawing(index) }
            #endif
            .contextMenu { attachmentActions(index) }
    }

    /// A code snippet: a monospaced field with auto-closing brackets and quotes, under a bar
    /// with Copy and the snippet's menu.
    private func codeSnippet(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Label("Code", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    copy(content.attachments[index].code ?? "")
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .labelStyle(.iconOnly)
                }
                .help("Copy the code")
                Menu {
                    attachmentActions(index)
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly)
                }
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 10)
            .padding(.top, 8)

            NoteTextView(
                text: codeBinding(index),
                style: .code,
                focusRequest: focusRequest?.target == .code(index) ? focusRequest?.id : nil,
                onSelectionChange: { _ in
                    insertionPoint = NoteContent.Position(textIndex: index + 1, offset: 0)
                    textSelection = nil
                },
                onEditingChange: { isEditingText = $0 }
            )
        }
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 10))
    }

    /// Edit (drawings on iPhone and iPad), Move Up, Move Down and Delete.
    @ViewBuilder
    private func attachmentActions(_ index: Int) -> some View {
        #if os(iOS) || os(visionOS)
        if content.attachments.indices.contains(index), content.attachments[index].drawing != nil {
            Button {
                openDrawing(index)
            } label: {
                Label("Edit Drawing", systemImage: "pencil.tip.crop.circle")
            }
        }
        #endif
        Button {
            move(index, by: -1)
        } label: {
            Label("Move Up", systemImage: "arrow.up")
        }
        .disabled(!content.canMoveAttachment(at: index, by: -1))
        Button {
            move(index, by: 1)
        } label: {
            Label("Move Down", systemImage: "arrow.down")
        }
        .disabled(!content.canMoveAttachment(at: index, by: 1))
        Button(role: .destructive) {
            endEditing()
            attachmentToDelete = index
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: Bindings

    /// Bindings that stay safe when a part goes away (an attachment was deleted and the
    /// texts around it joined) while a field still holds the old index.
    private func textBinding(_ index: Int) -> Binding<String> {
        Binding {
            content.texts.indices.contains(index) ? content.texts[index] : ""
        } set: { newValue in
            if content.texts.indices.contains(index) {
                content.texts[index] = newValue
            }
        }
    }

    private func codeBinding(_ index: Int) -> Binding<String> {
        Binding {
            content.attachments.indices.contains(index) ? content.attachments[index].code ?? "" : ""
        } set: { newValue in
            if content.attachments.indices.contains(index), content.attachments[index].code != nil {
                content.attachments[index] = .code(newValue)
            }
        }
    }

    private var isConfirmingAttachmentDelete: Binding<Bool> {
        Binding {
            attachmentToDelete != nil
        } set: { isShown in
            if !isShown { attachmentToDelete = nil }
        }
    }

    private var deleteAttachmentTitle: String {
        guard let attachmentToDelete, content.attachments.indices.contains(attachmentToDelete) else {
            return "Delete this item?"
        }
        return "Delete this \(content.attachments[attachmentToDelete].kindName)?"
    }

    private var isBlank: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && content.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    #if os(macOS)
    /// Text drops a trailing empty line, so add a space to keep the height of a new line.
    private var titleForSizing: String {
        title.isEmpty || title.hasSuffix("\n") ? title + " " : title
    }
    #endif

    // MARK: Actions

    private func requestFocus(_ target: FocusTarget) {
        focusRequest = (target, UUID())
    }

    private func move(_ index: Int, by step: Int) {
        content.moveAttachment(at: index, by: step)
        insertionPoint = nil
        save()
    }

    private func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }

    private func openDrawing(_ index: Int) {
        guard content.attachments.indices.contains(index), let drawing = content.attachments[index].drawing else { return }
        endEditing()
        drawingTarget = .existing(index)
        drawingDraft = drawing
        isDrawing = true
    }

    /// Puts the drawing back into the note when the drawing screen closes, then saves.
    /// An untouched drawing comes back unchanged; a cleared one is removed; an empty new
    /// one isn't added.
    private func finishDrawing() {
        switch drawingTarget {
        case .existing(let index):
            if content.attachments.indices.contains(index),
               let drawing = content.attachments[index].drawing, drawing != drawingDraft {
                content.replaceDrawing(at: index, with: drawingDraft)
                insertionPoint = nil
            }
        case .new:
            if let drawingDraft {
                let index = content.insert(.drawing(drawingDraft), at: newDrawingPosition)
                insertionPoint = NoteContent.Position(textIndex: index + 1, offset: 0)
            }
        }
        drawingDraft = nil
        save()
    }

    /// Hides the keyboard. On the Mac, clearing the focus alone would move it to the next
    /// field (the search field), so the window first stops all editing; on iOS the text
    /// views (UIKit, not SwiftUI fields) are asked to resign.
    private func endEditing() {
        #if os(macOS)
        NSApp.keyWindow?.makeFirstResponder(nil)
        #else
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        focusedField = nil
    }

    private func save() {
        switch NoteEditing.save(title: title, content: content, to: note, in: modelContext) {
        case .created(let saved), .updated(let saved):
            note = saved
        case .deleted:
            note = nil
        case .unchanged, .discarded:
            break
        }
    }

    private func delete(_ deleted: Note) {
        // Forget the note and its text first, so the save on disappear finds nothing to keep.
        note = nil
        title = ""
        content = NoteContent()
        NoteEditing.delete(deleted, in: modelContext)
        if let onDelete {
            onDelete()
        } else {
            dismiss()
        }
    }
}

#Preview("New note") {
    NavigationStack {
        NoteEditorView(note: nil)
    }
    .modelContainer(previewContainer)
}

#Preview("Edit note") {
    NavigationStack {
        NoteEditorView(note: SampleNotes.make()[2])
    }
    .modelContainer(previewContainer)
}
