// SwiftData model recording a single tracked usage of a photo asset
// (view, share, or export), written by both the app and the share extension.

import Foundation
import SwiftData

enum UsageEventType: String, Codable, CaseIterable {
    case view, share, export
}

@Model
final class UsageEvent {
    var assetLocalIdentifier: String = ""
    var eventTypeRaw: String = UsageEventType.view.rawValue
    var timestamp: Date = Date.distantPast

    init(assetLocalIdentifier: String, eventType: UsageEventType, timestamp: Date = .now) {
        self.assetLocalIdentifier = assetLocalIdentifier
        self.eventTypeRaw = eventType.rawValue
        self.timestamp = timestamp
    }

    var eventType: UsageEventType { UsageEventType(rawValue: eventTypeRaw) ?? .view }
}
