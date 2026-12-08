import SwiftUI
import SwiftData
#if os(macOS)
import AppKit
#endif

/// Creates a new note (`note == nil`) or edits an existing one. Changes are saved
/// when leaving the screen or when the app goes to the background; there's no Save button.
struct NoteEditorView: View {
    /// The title, or one of the note's text parts (`NoteContent.texts`).
    private enum Field: Hashable { case title, text(Int) }

    /// The drawing open in `DrawingEditorView`: one already in the note, or a new one.
    private enum DrawingTarget: Equatable { case existing(Int), new }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var note: Note?
    @State private var title: String
    /// The text and the drawings between it. Drawings are edited in `DrawingEditorView`
    /// on iPhone and iPad.
    @State private var content: NoteContent
    @State private var isDrawing = false
    @State private var drawingTarget = DrawingTarget.new
    /// The drawing being edited; `DrawingEditorView` writes it back on Done.
    @State private var drawingDraft: Data?
    /// The index of the drawing waiting for the delete confirmation.
    @State private var drawingToDelete: Int?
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

            // The note field: text and drawings, one after another, scroll together as one
            // page, like Apple Notes. Each text part grows with its content instead of
            // scrolling on its own, and drawings keep the full page width.
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(content.texts.indices), id: \.self) { index in
                        noteTextField(index)
                        if index < content.drawings.count {
                            drawingPicture(index)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            // Tapping the empty space below the note puts the cursor in the last text,
            // under the last drawing.
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { focusedField = .text(content.texts.count - 1) }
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
            #if os(iOS) || os(visionOS)
            ToolbarItem(placement: .primaryAction) {
                // Adds a new drawing below everything; type under it afterwards.
                Button(action: addDrawing) {
                    Label("Add Drawing", systemImage: "pencil.tip.crop.circle.badge.plus")
                }
            }
            #endif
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
            if focusedField != nil {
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
        .confirmationDialog("Delete this drawing?", isPresented: isConfirmingDrawingDelete, titleVisibility: .visible) {
            Button("Delete Drawing", role: .destructive) {
                if let drawingToDelete {
                    content.removeDrawing(at: drawingToDelete)
                    save()
                }
                drawingToDelete = nil
            }
        } message: {
            Text("The text around it stays.")
        }
        .sheet(isPresented: $isShowingSummary) {
            SummarySheet(title: title, text: content.plainText) { summary in
                content.insertAtTop(summary)
            }
        }
        .onAppear {
            if note == nil { focusedField = .title }
            summaryAvailability = NoteSummarizer.availability
        }
        .onDisappear(perform: save)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { save() }
        }
    }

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

    /// One text part, growing with its content (the note field scrolls as a whole). The first
    /// part has the "Note" placeholder; the last one, under a drawing, has "Text".
    @ViewBuilder
    private func noteTextField(_ index: Int) -> some View {
        let text = textBinding(index)
        let placeholder = index == 0 ? "Note" : (index == content.texts.count - 1 ? "Text" : "")
        #if os(macOS)
        // Same trick as the Mac title: a TextEditor (Return starts a new line) sized by a
        // hidden copy of the text, with its own scrolling off.
        Text(text.wrappedValue.isEmpty || text.wrappedValue.hasSuffix("\n") ? text.wrappedValue + " " : text.wrappedValue)
            .font(.body)
            .padding(.horizontal, 5) // the text view's own line padding
            .padding(.vertical, 2) // slack, so the last line is never clipped
            .frame(maxWidth: .infinity, alignment: .leading)
            .hidden()
            .overlay {
                TextEditor(text: text)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(true)
                    .focused($focusedField, equals: .text(index))
            }
            .overlay(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
        #else
        // A vertical TextField grows with its text, and Return starts a new line.
        TextField(placeholder, text: text, axis: .vertical)
            .font(.body)
            .focused($focusedField, equals: .text(index))
        #endif
    }

    /// A binding that stays safe when a text part goes away (a drawing was deleted and the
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

    /// Tapping a drawing opens it for editing on iPhone and iPad; the Mac only shows it.
    /// Its context menu can delete it (also on the Mac).
    @ViewBuilder
    private func drawingPicture(_ index: Int) -> some View {
        let data = content.drawings[index]
        #if os(iOS) || os(visionOS)
        // A tap gesture, not a Button: a Button took scroll drags as taps, so scrolling
        // past the drawing opened it (and the rest of the drag drew a line).
        DrawingPreview(data: data, maxHeight: nil, fillsPageWidth: true)
            .contentShape(Rectangle())
            .onTapGesture { openDrawing(index) }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Opens the drawing")
            .accessibilityAction { openDrawing(index) }
            .contextMenu {
                Button {
                    openDrawing(index)
                } label: {
                    Label("Edit Drawing", systemImage: "pencil.tip.crop.circle")
                }
                deleteDrawingButton(index)
            }
        #else
        DrawingPreview(data: data, maxHeight: nil, fillsPageWidth: true)
            .contentShape(Rectangle())
            .contextMenu { deleteDrawingButton(index) }
        #endif
    }

    private func deleteDrawingButton(_ index: Int) -> some View {
        Button(role: .destructive) {
            endEditing()
            drawingToDelete = index
        } label: {
            Label("Delete Drawing", systemImage: "trash")
        }
    }

    private var isConfirmingDrawingDelete: Binding<Bool> {
        Binding {
            drawingToDelete != nil
        } set: { isShown in
            if !isShown { drawingToDelete = nil }
        }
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

    private func openDrawing(_ index: Int) {
        guard content.drawings.indices.contains(index) else { return }
        endEditing()
        drawingTarget = .existing(index)
        drawingDraft = content.drawings[index]
        isDrawing = true
    }

    private func addDrawing() {
        endEditing()
        drawingTarget = .new
        drawingDraft = nil
        isDrawing = true
    }

    /// Puts the drawing back into the note when the drawing screen closes, then saves.
    /// An untouched drawing comes back unchanged; a cleared one is removed; an empty new
    /// one isn't added.
    private func finishDrawing() {
        switch drawingTarget {
        case .existing(let index):
            if content.drawings.indices.contains(index), content.drawings[index] != drawingDraft {
                content.replaceDrawing(at: index, with: drawingDraft)
            }
        case .new:
            if let drawingDraft {
                content.appendDrawing(drawingDraft)
            }
        }
        drawingDraft = nil
        save()
    }

    /// Hides the keyboard on iOS. On the Mac, clearing the focus alone would move it to
    /// the next field (the search field), so the window first stops all editing.
    private func endEditing() {
        #if os(macOS)
        NSApp.keyWindow?.makeFirstResponder(nil)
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
