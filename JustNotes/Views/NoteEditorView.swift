import SwiftUI
import SwiftData
#if os(macOS)
import AppKit
#endif

/// Creates a new note (`note == nil`) or edits an existing one. Changes are saved
/// when leaving the screen or when the app goes to the background; there's no Save button.
struct NoteEditorView: View {
    private enum Field { case title, text }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var note: Note?
    @State private var title: String
    @State private var text: String
    /// The note's PencilKit drawing, or nil. Edited in `DrawingEditorView` on iPhone and iPad.
    @State private var drawingData: Data?
    @State private var isDrawing = false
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
        _text = State(initialValue: note?.text ?? "")
        _drawingData = State(initialValue: note?.drawingData)
        self.onDelete = onDelete
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            titleField

            // The note field: the text and the drawing below it scroll together as one
            // page, like Apple Notes. The text grows with its content instead of scrolling
            // on its own, and the drawing keeps the full page width.
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    noteTextField
                    if let drawingData {
                        drawingPicture(drawingData)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            // Tapping the empty space below the note puts the cursor in the text.
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { focusedField = .text }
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
                Button {
                    endEditing()
                    isDrawing = true
                } label: {
                    Label("Draw", systemImage: "pencil.tip.crop.circle")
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
        .fullScreenCover(isPresented: $isDrawing, onDismiss: save) {
            DrawingEditorView(drawingData: $drawingData)
        }
        #elseif os(visionOS)
        .sheet(isPresented: $isDrawing, onDismiss: save) {
            DrawingEditorView(drawingData: $drawingData)
        }
        #endif
        .sheet(isPresented: $isShowingSummary) {
            SummarySheet(title: title, text: text) { summary in
                text = summary + "\n\n" + text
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

    /// The note's text, growing with its content (the note field scrolls as a whole).
    @ViewBuilder
    private var noteTextField: some View {
        #if os(macOS)
        // Same trick as the Mac title: a TextEditor (Return starts a new line) sized by a
        // hidden copy of the text, with its own scrolling off.
        Text(text.isEmpty || text.hasSuffix("\n") ? text + " " : text)
            .font(.body)
            .padding(.horizontal, 5) // the text view's own line padding
            .padding(.vertical, 2) // slack, so the last line is never clipped
            .frame(maxWidth: .infinity, alignment: .leading)
            .hidden()
            .overlay {
                TextEditor(text: $text)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(true)
                    .focused($focusedField, equals: .text)
            }
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Note")
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
        #else
        // A vertical TextField grows with its text, and Return starts a new line.
        TextField("Note", text: $text, axis: .vertical)
            .font(.body)
            .focused($focusedField, equals: .text)
        #endif
    }

    /// Tapping the drawing opens it for editing on iPhone and iPad; the Mac only shows it.
    @ViewBuilder
    private func drawingPicture(_ data: Data) -> some View {
        #if os(iOS) || os(visionOS)
        // A tap gesture, not a Button: a Button took scroll drags as taps, so scrolling
        // past the drawing opened it (and the rest of the drag drew a line).
        DrawingPreview(data: data, maxHeight: nil, fillsPageWidth: true)
            .contentShape(Rectangle())
            .onTapGesture(perform: openDrawing)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Opens the drawing")
            .accessibilityAction { openDrawing() }
        #else
        DrawingPreview(data: data, maxHeight: nil, fillsPageWidth: true)
        #endif
    }

    private var isBlank: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    #if os(macOS)
    /// Text drops a trailing empty line, so add a space to keep the height of a new line.
    private var titleForSizing: String {
        title.isEmpty || title.hasSuffix("\n") ? title + " " : title
    }
    #endif

    private func openDrawing() {
        endEditing()
        isDrawing = true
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
        switch NoteEditing.save(title: title, text: text, drawing: drawingData, to: note, in: modelContext) {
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
        text = ""
        drawingData = nil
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
