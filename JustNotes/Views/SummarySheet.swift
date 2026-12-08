import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Summarizes the note with Apple Intelligence as soon as it opens, then offers
/// Copy, Insert at Top and Try Again. Closing the sheet cancels a summary in progress.
struct SummarySheet: View {
    private enum Phase: Equatable {
        case working(part: Int, of: Int)
        case done(String)
        case failed(String)
    }

    let title: String
    let text: String
    /// Puts the summary at the top of the note's text.
    let onInsert: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.working(part: 0, of: 0)
    @State private var attempt = 0
    @State private var didCopy = false

    var body: some View {
        NavigationStack {
            content
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .navigationTitle("Summary")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .task(id: attempt) { await summarize() }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 260)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .working(let part, let total):
            VStack(spacing: 12) {
                ProgressView()
                Text(total > 1 ? "Summarizing part \(part) of \(total)…" : "Summarizing…")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .done(let summary):
            VStack(alignment: .leading, spacing: 16) {
                ScrollView {
                    Text(summary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Label("Made on this device by Apple Intelligence. Check it before you rely on it.",
                      systemImage: "apple.intelligence")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button(didCopy ? "Copied" : "Copy", systemImage: didCopy ? "checkmark" : "doc.on.doc") {
                        copy(summary)
                    }
                    Button("Insert at Top", systemImage: "text.insert") {
                        onInsert(summary)
                        dismiss()
                    }
                    Spacer()
                    Button("Try Again", systemImage: "arrow.clockwise") { attempt += 1 }
                }
                .buttonStyle(.bordered)
            }

        case .failed(let message):
            ContentUnavailableView {
                Label("No summary", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { attempt += 1 }
            }
        }
    }

    private func summarize() async {
        phase = .working(part: 0, of: 0)
        didCopy = false
        do {
            let summary = try await NoteSummarizer.summarize(title: title, text: text) { done, total in
                phase = .working(part: done, of: total)
            }
            phase = .done(summary)
        } catch is CancellationError {
            // The sheet was closed or Try Again started a new attempt.
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    private func copy(_ summary: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summary, forType: .string)
        #else
        UIPasteboard.general.string = summary
        #endif
        didCopy = true
    }
}

#Preview {
    SummarySheet(title: "Meeting notes", text: SampleNotes.make()[2].text, onInsert: { _ in })
}
