import SwiftUI
import SwiftData

struct NoteCard: View {
    let note: Note
    /// Highlighted while the note is open in the split view's editor.
    var isSelected = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Title is always shown in full; text grows from 1 to 7 lines, like Google Keep.
            // Either one may be empty (a note can be only a drawing); the editor removes empty notes.
            if !note.title.isEmpty {
                Text(note.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !note.text.isEmpty {
                // Headings, lists, underline and strikethrough without their Markdown marks.
                Text(MarkdownStyling.cardText(note.text))
                    .font(.subheadline)
                    .lineLimit(7)
            }

            switch note.firstPicture {
            case .drawing(let data):
                DrawingPreview(data: data, maxHeight: 120)
            case .photo(let data):
                PhotoView(data: data, maxHeight: 120)
            case .code, nil:
                EmptyView()
            }

            Text(note.updatedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

#Preview {
    NoteCard(note: Note(title: "Shopping list", text: "Milk\nEggs\nBread"))
        .frame(width: 180)
        .padding()
}
