import SwiftUI
import SwiftData
#if os(macOS)
import AppKit
#endif

@main
struct JustNotesApp: App {
    let container: ModelContainer
    @State private var autoExport = AutoExport()
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .system

    init() {
        do {
            container = try NotesContainer.make()
        } catch {
            fatalError("Failed to create model container: \(error)")
        }
        // A fresh install starts with no notes; the sample notes are only for previews.
    }

    var body: some Scene {
        WindowGroup {
            NotesListView()
                .environment(autoExport)
                #if os(macOS)
                .onChange(of: appearance, initial: true) { old, new in
                    // No fade at launch, only when the user picks another mode.
                    new.apply(animated: old != new)
                }
                #else
                .preferredColorScheme(appearance.colorScheme)
                #endif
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
