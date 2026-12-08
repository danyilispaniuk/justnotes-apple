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

            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .focused($focusedField, equals: .text)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Note")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }

            if let drawingData {
                drawingPreview(drawingData)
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

    /// Tapping the drawing opens it for editing on iPhone and iPad; the Mac only shows it.
    @ViewBuilder
    private func drawingPreview(_ data: Data) -> some View {
        #if os(iOS) || os(visionOS)
        Button {
            endEditing()
            isDrawing = true
        } label: {
            DrawingPreview(data: data, maxHeight: 180)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the drawing")
        #else
        DrawingPreview(data: data, maxHeight: 180)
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
