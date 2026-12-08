#if os(iOS) || os(visionOS)
import PencilKit
import SwiftUI

/// Full-screen drawing for a note. **Done** hands the drawing back (nil when it's empty);
/// an untouched drawing is handed back as it was, so opening and closing doesn't count as an edit.
struct DrawingEditorView: View {
    @Binding var drawingData: Data?
    @Environment(\.dismiss) private var dismiss
    private let initialDrawing: PKDrawing
    /// nil until the user draws, erases or clears.
    @State private var editedDrawing: PKDrawing?
    @State private var clearRequests = 0
    @State private var isConfirmingClear = false

    init(drawingData: Binding<Data?>) {
        _drawingData = drawingData
        initialDrawing = drawingData.wrappedValue.flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
    }

    var body: some View {
        NavigationStack {
            DrawingCanvas(initialDrawing: initialDrawing, clearRequests: clearRequests) { drawing in
                editedDrawing = drawing
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("Drawing")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(uiColor: .systemBackground))
            #endif
            .toolbar {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Clear", role: .destructive) { isConfirmingClear = true }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: finish)
                }
            }
            .confirmationDialog("Clear the drawing?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) { clearRequests += 1 }
            }
        }
    }

    private func finish() {
        if let editedDrawing {
            drawingData = DrawingStorage.data(for: editedDrawing)
        }
        dismiss()
    }
}

#Preview {
    DrawingEditorView(drawingData: .constant(nil))
}
#endif
