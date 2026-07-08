// SwiftData cache of expensive per-asset metadata (file size, edit status)
// plus the last computed unused-score, keyed by PHAsset localIdentifier.

import Foundation
import SwiftData

@Model
final class AssetScoreRecord {
    @Attribute(.unique) var assetLocalIdentifier: String = ""
    var score: Int = 0
    var fileSize: Int64 = 0
    var isEdited: Bool = false
    var isScreenshot: Bool = false
    var isVideo: Bool = false
    var creationDate: Date?
    var modificationDate: Date?    // PHAsset.modificationDate at compute time (staleness check)
    var computedAt: Date = Date.distantPast

    init(assetLocalIdentifier: String) {
        self.assetLocalIdentifier = assetLocalIdentifier
    }
}
