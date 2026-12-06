import SwiftUI
import SwiftData

@main
struct JustNotesApp: App {
    let container: ModelContainer
    @State private var autoExport = AutoExport()

    init() {
        do {
            container = try NotesContainer.make()
        } catch {
            fatalError("Failed to create model container: \(error)")
        }

        // With sync on, each new device would add its own copy of the samples, and
        // the user's real notes may still be on their way from iCloud. So no samples.
        guard !CloudSync.isEnabled else { return }
        do {
            try SampleNotes.seedIfNeeded(context: container.mainContext)
        } catch {
            print("Failed to seed sample notes: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            NotesListView()
                .environment(autoExport)
                // Every create, edit and delete ends with a save, so exporting after each
                // save keeps the Markdown files current. Also once at launch.
                .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
                    autoExport.export(from: container.mainContext)
                }
                .task {
                    autoExport.export(from: container.mainContext)
                }
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 900, height: 650)
        #endif
    }
}
