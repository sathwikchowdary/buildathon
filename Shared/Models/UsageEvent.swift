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
    /// For share events initiated inside the app: the destination the user picked
    /// (e.g. "WhatsApp"), derived from UIActivityViewController's activityType.
    /// nil when unknown — iOS never reveals destinations the app didn't mediate.
    var destination: String?

    init(assetLocalIdentifier: String, eventType: UsageEventType, timestamp: Date = .now, destination: String? = nil) {
        self.assetLocalIdentifier = assetLocalIdentifier
        self.eventTypeRaw = eventType.rawValue
        self.timestamp = timestamp
        self.destination = destination
    }

    var eventType: UsageEventType { UsageEventType(rawValue: eventTypeRaw) ?? .view }
}
