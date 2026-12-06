import Foundation
import SwiftData

enum CloudSync {
    /// iCloud sync between the user's devices. Off until the app is signed with a paid
    /// Apple Developer (or school) team that has the iCloud capability; see CLAUDE.md.
    static let isEnabled = false

    /// Must match the CloudKit container added under Signing & Capabilities → iCloud.
    static let containerIdentifier = "iCloud.com.danyilispaniuk.justnotes"
}

enum NotesContainer {
    /// The one place the SwiftData store is set up, for the app, previews and tests.
    static func make(syncEnabled: Bool = CloudSync.isEnabled, inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            isStoredInMemoryOnly: inMemory,
            // Explicitly local when sync is off. The default (`.automatic`) would start
            // syncing on its own as soon as the app gets an iCloud entitlement.
            cloudKitDatabase: syncEnabled ? .private(CloudSync.containerIdentifier) : .none
        )
        return try ModelContainer(for: Note.self, configurations: configuration)
    }
}
