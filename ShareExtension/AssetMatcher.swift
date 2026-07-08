// AssetMatcher.swift
// Matches shared image data back to a library asset via the perceptual-hash
// index in the shared database. Never touches PhotoKit (no extra permission).

import Foundation
import SwiftData
import UniformTypeIdentifiers

struct AssetMatcher {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    /// Matches raw image data: hash it, then find the closest indexed asset.
    /// Falls back to an "unmatched-dhash:<hex>" identifier the app reconciles
    /// later, or the all-zero sentinel when the data cannot be hashed.
    func matchIdentifier(forImageData data: Data) -> String {
        matchIdentifier(forHash: PerceptualHash.dHash(forImageData: data))
    }

    /// Same matching for a pre-computed hash (lets callers hash inside item-provider
    /// callbacks so full image data is never retained). `nil` or 0 means
    /// "couldn't hash" — those log the zero sentinel and are never reconciled.
    func matchIdentifier(forHash hash: UInt64?) -> String {
        guard let hash, hash != 0 else {
            return AppConfig.unmatchedEventPrefix + "0000000000000000"
        }

        let records = (try? context.fetch(FetchDescriptor<AssetHashRecord>())) ?? []
        var bestID: String?
        var bestDistance = PerceptualHash.matchThreshold + 1
        for record in records {
            let distance = PerceptualHash.hammingDistance(hash, record.dHash)
            if distance < bestDistance {
                bestDistance = distance
                bestID = record.assetLocalIdentifier
            }
        }

        if let bestID, bestDistance <= PerceptualHash.matchThreshold {
            return bestID
        }
        return AppConfig.unmatchedEventPrefix + String(format: "%016llx", hash)
    }
}
