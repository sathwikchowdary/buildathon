// Global constants shared between the PhotoPulse app and the share extension:
// App Group ID, protection rules, and UserDefaults settings keys.

import Foundation

enum AppConfig {
    /// App Group shared between app and share extension. README tells users to
    /// change this together with their bundle identifiers.
    static let appGroupID = "group.com.photopulse.app"
    /// Album names (case-insensitive) whose members are auto-protected.
    static let protectedAlbumNames: Set<String> = ["keep", "protected"]
    /// The recency window: a tracked usage event within this many months means the
    /// asset counts as "in use" (and is protected when auto-protection is on).
    /// Photos newer than this window are never suggested — too new to judge.
    static let recentUsageWindowMonths = 3
    /// Identifier prefix used by the share extension when it cannot match a shared
    /// image to a PHAsset. Format: "unmatched-dhash:<16 lowercase hex chars>".
    static let unmatchedEventPrefix = "unmatched-dhash:"
}

enum SettingsKeys {
    static let hasCompletedOnboarding  = "hasCompletedOnboarding"   // Bool, default false
    static let notificationsEnabled   = "notificationsEnabled"     // Bool, default false
    static let autoProtectFavorites   = "autoProtectFavorites"     // Bool, default true
    static let autoProtectKeepAlbums  = "autoProtectKeepAlbums"    // Bool, default true
    static let autoProtectRecentlyUsed = "autoProtectRecentlyUsed" // Bool, default true
}
