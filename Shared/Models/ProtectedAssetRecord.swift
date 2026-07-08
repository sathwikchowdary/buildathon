// SwiftData model marking an asset as protected from deletion. Only .manual
// records are persisted; the other reasons exist for in-memory scoring use.

import Foundation
import SwiftData

enum ProtectionReason: String, Codable {
    case manual        // user long-pressed "Protect forever" / swiped right
    case favorite
    case keepAlbum
    case recentUse
}

@Model
final class ProtectedAssetRecord {
    @Attribute(.unique) var assetLocalIdentifier: String = ""
    var reasonRaw: String = ProtectionReason.manual.rawValue
    var protectedAt: Date = Date.distantPast

    init(assetLocalIdentifier: String, reason: ProtectionReason, protectedAt: Date = .now) {
        self.assetLocalIdentifier = assetLocalIdentifier
        self.reasonRaw = reason.rawValue
        self.protectedAt = protectedAt
    }

    var reason: ProtectionReason { ProtectionReason(rawValue: reasonRaw) ?? .manual }
}
