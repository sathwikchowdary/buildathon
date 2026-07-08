// Writes and queries UsageEvent records; used by the app for view/share/export
// tracking and by the share extension to record shares.

import Foundation
import SwiftData

struct UsageEventLogger {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    /// Inserts a UsageEvent and saves. Never throws to callers; log failures internally.
    func log(_ type: UsageEventType, assetLocalIdentifier: String, destination: String? = nil) {
        let event = UsageEvent(assetLocalIdentifier: assetLocalIdentifier, eventType: type, destination: destination)
        context.insert(event)
        do {
            try context.save()
        } catch {
            context.rollback()
            NSLog("UsageEventLogger: failed to save %@ event for %@: %@",
                  type.rawValue, assetLocalIdentifier, String(describing: error))
        }
    }

    /// Most recent event timestamp per identifier, across ALL events (view, share,
    /// or export). Excludes identifiers with the unmatched prefix. Used for display
    /// ("last used 2 weeks ago") — a plain view counts here.
    func lastUsageByAsset() throws -> [String: Date] {
        let prefix = AppConfig.unmatchedEventPrefix
        let descriptor = FetchDescriptor<UsageEvent>(
            predicate: #Predicate { !$0.assetLocalIdentifier.starts(with: prefix) }
        )
        let events = try context.fetch(descriptor)
        return Self.latestTimestamp(from: events)
    }

    /// Most recent APP SHARE per identifier — a share event only, excluding plain
    /// views AND exports. This is what drives the cleanup-bucket recency window and
    /// the "recently shared" auto-protection rule: a photo counts as "in use" only
    /// when it actually went to another app (WhatsApp, Instagram, Mail, …) — via
    /// the in-app share sheet (destination recorded) or the share extension
    /// (destination unknown, but it was picked in some app's share flow). Glancing
    /// at a photo or saving a copy is not enough.
    func lastMeaningfulUseByAsset() throws -> [String: Date] {
        let prefix = AppConfig.unmatchedEventPrefix
        let shareRaw = UsageEventType.share.rawValue
        let descriptor = FetchDescriptor<UsageEvent>(
            predicate: #Predicate {
                !$0.assetLocalIdentifier.starts(with: prefix) &&
                $0.eventTypeRaw == shareRaw
            }
        )
        let events = try context.fetch(descriptor)
        return Self.latestTimestamp(from: events)
    }

    private static func latestTimestamp(from events: [UsageEvent]) -> [String: Date] {
        var latest: [String: Date] = [:]
        latest.reserveCapacity(events.count)
        for event in events {
            if let existing = latest[event.assetLocalIdentifier], existing >= event.timestamp {
                continue
            }
            latest[event.assetLocalIdentifier] = event.timestamp
        }
        return latest
    }

    /// Distinct asset identifiers with ≥1 event whose timestamp falls in the given
    /// month (any calendar month containing `monthStart`).
    func usedAssetIDs(inMonthOf monthStart: Date) throws -> Set<String> {
        guard let monthInterval = Calendar.current.dateInterval(of: .month, for: monthStart) else {
            return []
        }
        let start = monthInterval.start
        let end = monthInterval.end
        let descriptor = FetchDescriptor<UsageEvent>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end }
        )
        let events = try context.fetch(descriptor)
        return Set(events.map(\.assetLocalIdentifier))
    }

    /// All events with identifier prefix AppConfig.unmatchedEventPrefix.
    func unmatchedEvents() throws -> [UsageEvent] {
        let prefix = AppConfig.unmatchedEventPrefix
        let descriptor = FetchDescriptor<UsageEvent>(
            predicate: #Predicate { $0.assetLocalIdentifier.starts(with: prefix) },
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
        return try context.fetch(descriptor)
    }
}
