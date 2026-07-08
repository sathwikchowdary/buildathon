// Global constants shared between the PhotoPulse app and the share extension:
// App Group ID, protection rules, and UserDefaults settings keys.

import Foundation

enum AppConfig {
    /// App Group shared between app and share extension. README tells users to
    /// change this together with their bundle identifiers.
    static let appGroupID = "group.com.photopulse.app"
    /// Album names (case-insensitive) whose members are auto-protected.
    static let protectedAlbumNames: Set<String> = ["keep", "protected"]
    /// A tracked usage event within this many months ⇒ asset is protected (score 0).
    static let recentUsageWindowMonths = 6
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
