// SwiftData model indexing perceptual (difference) hashes of photo assets so
// the share extension can match shared image data back to a PHAsset.

import Foundation
import SwiftData

@Model
final class AssetHashRecord {
    @Attribute(.unique) var assetLocalIdentifier: String = ""
    var dHashBits: Int64 = 0          // store UInt64 via Int64(bitPattern:)
    var computedAt: Date = Date.distantPast

    init(assetLocalIdentifier: String, dHash: UInt64, computedAt: Date = .now) {
        self.assetLocalIdentifier = assetLocalIdentifier
        self.dHashBits = Int64(bitPattern: dHash)
        self.computedAt = computedAt
    }

    var dHash: UInt64 { UInt64(bitPattern: dHashBits) }
}
