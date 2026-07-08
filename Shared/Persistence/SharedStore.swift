// Builds the SwiftData ModelContainer stored in the App Group so the app and
// the share extension read and write the same database.

import Foundation
import SwiftData

enum SharedStore {
    /// Container for ALL four models, stored in the App Group so the share
    /// extension sees the same database.
    static func makeContainer() throws -> ModelContainer {
        let schema = Schema([
            UsageEvent.self,
            ProtectedAssetRecord.self,
            AssetScoreRecord.self,
            AssetHashRecord.self
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            groupContainer: .identifier(AppConfig.appGroupID),
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
