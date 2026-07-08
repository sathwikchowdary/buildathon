//  ScoringEngine.swift
//  Pure unused-photo scoring logic plus the shared value types
//  (CleanupBucket, ScoredAsset, MediaTypeFilter, GridFilter, MonthlyReportData).

import Foundation

// MARK: - Cleanup buckets

enum CleanupBucket: String, CaseIterable, Identifiable {
    case safeToDelete     // score >= 70
    case probablyUnused   // 40...69
    case inUse            // < 40 (includes protected)

    var id: String { rawValue }

    var title: String {
        switch self {
        case .safeToDelete: "Safe to Delete"
        case .probablyUnused: "Probably Unused"
        case .inUse: "In Use / Protected"
        }
    }

    var systemImage: String {
        switch self {
        case .safeToDelete: "trash"
        case .probablyUnused: "questionmark.circle"
        case .inUse: "checkmark.shield"
        }
    }

    static func bucket(forScore score: Int) -> CleanupBucket {
        if score >= 70 { return .safeToDelete }
        if score >= 40 { return .probablyUnused }
        return .inUse
    }
}

// MARK: - Scored asset

struct ScoredAsset: Identifiable, Hashable, Sendable {
    let id: String            // PHAsset.localIdentifier
    let score: Int            // 0...100 (0 when protected)
    let fileSize: Int64       // bytes, 0 if unknown
    let creationDate: Date?
    let lastUsedAt: Date?     // nil = "never tracked"
    let isProtected: Bool
    let protectionReason: ProtectionReason?  // nil unless isProtected
    let isVideo: Bool
    let isScreenshot: Bool
    let isFavorite: Bool

    var bucket: CleanupBucket { CleanupBucket.bucket(forScore: score) }
}

// MARK: - Grid filtering

enum MediaTypeFilter: String, CaseIterable, Identifiable {
    case all, photos, videos, screenshots

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .photos: "Photos"
        case .videos: "Videos"
        case .screenshots: "Screenshots"
        }
    }
}

struct GridFilter: Equatable {
    var monthStart: Date?          // nil = all months (start-of-month date otherwise)
    var mediaType: MediaTypeFilter = .all
    var bucket: CleanupBucket?     // nil = all buckets

    init(monthStart: Date? = nil, mediaType: MediaTypeFilter = .all, bucket: CleanupBucket? = nil) {
        self.monthStart = monthStart
        self.mediaType = mediaType
        self.bucket = bucket
    }
}

// MARK: - Monthly report

struct MonthlyReportData: Sendable {
    struct MonthStat: Identifiable, Sendable {
        let id: String        // "yyyy-MM"
        let monthStart: Date
        let usedCount: Int
        let untouchedCount: Int
    }

    let currentMonthUsed: Int
    let currentMonthUntouched: Int
    let unusedBytes: Int64            // total bytes in safeToDelete + probablyUnused
    let monthlyStats: [MonthStat]     // oldest→newest, last 6 months incl. current
}

// MARK: - Scoring engine

/// Stateless engine that turns per-asset facts into a `ScoredAsset` per the
/// PhotoPulse scoring rules. Pure and synchronous, safe to call off the main actor.
enum ScoringEngine {

    /// User-configurable auto-protection switches (defaults are all on).
    struct Settings: Sendable {
        let autoProtectFavorites: Bool
        let autoProtectKeepAlbums: Bool
        let autoProtectRecentlyUsed: Bool

        static func fromUserDefaults(_ defaults: UserDefaults = .standard) -> Settings {
            Settings(
                autoProtectFavorites: (defaults.object(forKey: SettingsKeys.autoProtectFavorites) as? Bool) ?? true,
                autoProtectKeepAlbums: (defaults.object(forKey: SettingsKeys.autoProtectKeepAlbums) as? Bool) ?? true,
                autoProtectRecentlyUsed: (defaults.object(forKey: SettingsKeys.autoProtectRecentlyUsed) as? Bool) ?? true
            )
        }
    }

    /// Everything the engine needs to know about one asset. Plain values only, so
    /// the engine stays independent of PhotoKit and trivially testable.
    struct Inputs: Sendable {
        let isFavorite: Bool
        let isScreenshot: Bool
        let isVideo: Bool
        let creationDate: Date?
        let fileSize: Int64
        let isEdited: Bool
        let isManuallyProtected: Bool
        let isInKeepAlbum: Bool
        let isInAnyUserAlbum: Bool
        let lastUsedAt: Date?
    }

    /// Computes the full `ScoredAsset` for one asset.
    static func evaluate(id: String, inputs: Inputs, settings: Settings, now: Date = .now) -> ScoredAsset {
        // Protection short-circuit: score 0, precedence manual > favorite > keepAlbum > recentUse.
        if let reason = protectionReason(for: inputs, settings: settings, now: now) {
            return ScoredAsset(
                id: id,
                score: 0,
                fileSize: inputs.fileSize,
                creationDate: inputs.creationDate,
                lastUsedAt: inputs.lastUsedAt,
                isProtected: true,
                protectionReason: reason,
                isVideo: inputs.isVideo,
                isScreenshot: inputs.isScreenshot,
                isFavorite: inputs.isFavorite
            )
        }

        // Additive score, capped at 100. Tracked usage older than the recent-use
        // window carries no penalty and no protection — the asset scores normally.
        var score = 0
        if !inputs.isFavorite { score += 20 }
        if !inputs.isEdited { score += 15 }
        if !inputs.isInAnyUserAlbum { score += 20 }
        score += agePoints(creationDate: inputs.creationDate, now: now)
        if inputs.isScreenshot { score += 15 }
        score = min(score, 100)

        return ScoredAsset(
            id: id,
            score: score,
            fileSize: inputs.fileSize,
            creationDate: inputs.creationDate,
            lastUsedAt: inputs.lastUsedAt,
            isProtected: false,
            protectionReason: nil,
            isVideo: inputs.isVideo,
            isScreenshot: inputs.isScreenshot,
            isFavorite: inputs.isFavorite
        )
    }

    /// Returns the applicable protection reason, or nil when the asset is unprotected.
    static func protectionReason(for inputs: Inputs, settings: Settings, now: Date = .now) -> ProtectionReason? {
        if inputs.isManuallyProtected {
            return .manual
        }
        if inputs.isFavorite && settings.autoProtectFavorites {
            return .favorite
        }
        if inputs.isInKeepAlbum && settings.autoProtectKeepAlbums {
            return .keepAlbum
        }
        if settings.autoProtectRecentlyUsed,
           let lastUsed = inputs.lastUsedAt,
           let cutoff = Calendar.current.date(byAdding: .month,
                                              value: -AppConfig.recentUsageWindowMonths,
                                              to: now),
           lastUsed >= cutoff {
            return .recentUse
        }
        return nil
    }

    /// Contract ordering: fileSize descending, ties by creationDate ascending
    /// (oldest first), final deterministic tiebreak on id.
    static func sortForDisplay(_ assets: [ScoredAsset]) -> [ScoredAsset] {
        assets.sorted { lhs, rhs in
            if lhs.fileSize != rhs.fileSize { return lhs.fileSize > rhs.fileSize }
            let lhsDate = lhs.creationDate ?? .distantPast
            let rhsDate = rhs.creationDate ?? .distantPast
            if lhsDate != rhsDate { return lhsDate < rhsDate }
            return lhs.id < rhs.id
        }
    }

    /// Tiered age points: <12mo = 0, >=12mo = 10, >=24mo = 12, >=36mo = 15.
    private static func agePoints(creationDate: Date?, now: Date) -> Int {
        guard let creationDate else { return 0 }
        let months = Calendar.current.dateComponents([.month], from: creationDate, to: now).month ?? 0
        switch months {
        case ..<12: return 0
        case 12..<24: return 10
        case 24..<36: return 12
        default: return 15
        }
    }
}
