import Foundation
import Observation
import SwiftData

/// Keeps a Markdown copy of every note in a folder the user picked once.
/// The folder is remembered as a bookmark, so it survives relaunches.
/// Exports run after every save of the notes (see `JustNotesApp`).
@MainActor
@Observable
final class AutoExport {
    static let bookmarkKey = "exportFolderBookmark"

    /// Name of the picked folder, or nil when auto export is off.
    private(set) var folderName: String?
    private(set) var lastExport: Date?
    private(set) var lastExportCount = 0
    private(set) var lastError: String?

    var isOn: Bool { folderName != nil }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var exportTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        folderName = resolveFolder()?.lastPathComponent
    }

    /// Remembers a folder picked with `fileImporter` and exports right away.
    func chooseFolder(_ url: URL, context: ModelContext) {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let bookmark = try url.bookmarkData(options: Self.bookmarkCreationOptions,
                                                includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(bookmark, forKey: Self.bookmarkKey)
            folderName = url.lastPathComponent
            lastError = nil
            lastExport = nil
            export(from: context)
        } catch {
            lastError = "Couldn't use this folder: \(error.localizedDescription)"
        }
    }

    /// Turns auto export off. Files already exported stay where they are.
    func stop() {
        exportTask?.cancel()
        defaults.removeObject(forKey: Self.bookmarkKey)
        folderName = nil
        lastExport = nil
        lastError = nil
    }

    func report(_ error: Error) {
        lastError = error.localizedDescription
    }

    /// Writes all notes to the folder in the background. Does nothing when auto export is off.
    /// Exports run one after another, so a newer one always finishes last.
    func export(from context: ModelContext) {
        guard isOn, let folder = resolveFolder() else { return }

        let notes: [ExportedNote]
        do {
            notes = try context.fetch(FetchDescriptor<Note>()).map(ExportedNote.init)
        } catch {
            lastError = "Couldn't read the notes: \(error.localizedDescription)"
            return
        }
        let files = MarkdownExport.files(for: notes)

        let previous = exportTask
        exportTask = Task {
            await previous?.value
            let result = await Task.detached(priority: .utility) {
                Result { try MarkdownExport.writeToPickedFolder(files, pickedFolder: folder) }
            }.value
            // Stopped (or switched folders) while this export was running.
            guard isOn else { return }
            switch result {
            case .success(let summary):
                lastExport = .now
                lastExportCount = summary.total
                lastError = nil
            case .failure(let error):
                lastError = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Bookmark

    private func resolveFolder() -> URL? {
        guard let bookmark = defaults.data(forKey: Self.bookmarkKey) else { return nil }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: Self.bookmarkResolutionOptions,
                                 relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            lastError = "The export folder can't be found. Choose it again."
            return nil
        }
        if isStale {
            // The folder moved or was renamed: save a fresh bookmark.
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess { url.stopAccessingSecurityScopedResource() }
            }
            if let fresh = try? url.bookmarkData(options: Self.bookmarkCreationOptions,
                                                 includingResourceValuesForKeys: nil, relativeTo: nil) {
                defaults.set(fresh, forKey: Self.bookmarkKey)
            }
            folderName = url.lastPathComponent
        }
        return url
    }

    #if os(macOS)
    private static let bookmarkCreationOptions: URL.BookmarkCreationOptions = .withSecurityScope
    private static let bookmarkResolutionOptions: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
    private static let bookmarkCreationOptions: URL.BookmarkCreationOptions = []
    private static let bookmarkResolutionOptions: URL.BookmarkResolutionOptions = []
    #endif
}
