// App entry point: builds the shared App-Group ModelContainer, owns the
// app-wide LibraryModel, and injects both into the SwiftUI environment.

import SwiftUI
import SwiftData

@main
struct PhotoPulseApp: App {
    /// The single App-Group-backed SwiftData container shared with the extension.
    private static let sharedContainer: ModelContainer = {
        do {
            return try SharedStore.makeContainer()
        } catch {
            fatalError(
                """
                PhotoPulse could not create its shared SwiftData container: \(error)

                This is almost always an App Group configuration problem. In Xcode, \
                open Signing & Capabilities for BOTH the PhotoPulse app target and \
                the share-extension target and make sure the App Group \
                "\(AppConfig.appGroupID)" is enabled for each. If you changed the \
                bundle identifiers, update AppConfig.appGroupID (and the entitlements) \
                to match your own App Group identifier.
                """
            )
        }
    }()

    @State private var library = LibraryModel(modelContainer: PhotoPulseApp.sharedContainer)

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .modelContainer(PhotoPulseApp.sharedContainer)
                .task {
                    // Start watching PhotoKit for external changes as soon as the
                    // UI is up; the observer triggers rescans on library edits.
                    library.startObservingLibraryChanges()
                }
        }
    }
}
