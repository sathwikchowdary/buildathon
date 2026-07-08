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

    /// Most recent event timestamp per identifier, across ALL events.
    /// Excludes identifiers with the unmatched prefix.
    func lastUsageByAsset() throws -> [String: Date] {
        let prefix = AppConfig.unmatchedEventPrefix
        let descriptor = FetchDescriptor<UsageEvent>(
            predicate: #Predicate { !$0.assetLocalIdentifier.starts(with: prefix) }
        )
        let events = try context.fetch(descriptor)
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
