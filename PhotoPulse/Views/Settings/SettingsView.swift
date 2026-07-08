// Settings screen: protection rules, monthly notification, photo-library access,
// data reset actions, and an about section explaining how scoring works.

import SwiftUI
import Photos
import UIKit

struct SettingsView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.openURL) private var openURL

    @AppStorage(SettingsKeys.autoProtectFavorites) private var autoProtectFavorites = true
    @AppStorage(SettingsKeys.autoProtectKeepAlbums) private var autoProtectKeepAlbums = true
    @AppStorage(SettingsKeys.autoProtectRecentlyUsed) private var autoProtectRecentlyUsed = true
    @AppStorage(SettingsKeys.notificationsEnabled) private var notificationsEnabled = false

    @State private var showResetProtectionsDialog = false
    @State private var showResetTrackingDialog = false
    @State private var showNotificationsDeniedAlert = false
    @State private var isRevertingNotificationsToggle = false
    @State private var isScoringExplainerExpanded = false

    var body: some View {
        Form {
            protectionSection
            notificationsSection
            photoAccessSection
            dataSection
            aboutSection
        }
        .navigationTitle("Settings")
        .confirmationDialog(
            "Reset manual protections?",
            isPresented: $showResetProtectionsDialog,
            titleVisibility: .visible
        ) {
            Button("Reset Manual Protections", role: .destructive) {
                library.resetManualProtections()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Photos you protected by hand will be scored normally again. "
                + "Favorites, \u{201C}Keep\u{201D} albums, and recently used photos "
                + "stay protected by the rules above.")
        }
        .confirmationDialog(
            "Reset tracking data?",
            isPresented: $showResetTrackingDialog,
            titleVisibility: .visible
        ) {
            Button("Reset Tracking Data", role: .destructive) {
                library.resetTrackingData()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This erases all recorded views, shares, and exports, plus cached "
                + "scores and photo hashes. Your photos themselves are not touched.")
        }
        .alert("Notifications Are Off", isPresented: $showNotificationsDeniedAlert) {
            Button("Open Settings") {
                openAppSettings()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("To get a monthly cleanup reminder, allow notifications for "
                + "PhotoPulse in the Settings app.")
        }
        .onChange(of: autoProtectFavorites) { _, _ in
            rescan()
        }
        .onChange(of: autoProtectKeepAlbums) { _, _ in
            rescan()
        }
        .onChange(of: autoProtectRecentlyUsed) { _, _ in
            rescan()
        }
        .onChange(of: notificationsEnabled) { _, newValue in
            handleNotificationsToggle(newValue)
        }
    }

    // MARK: - Sections

    private var protectionSection: some View {
        Section {
            Toggle("Protect Favorites", isOn: $autoProtectFavorites)
            Toggle("Protect \u{201C}Keep\u{201D} Albums", isOn: $autoProtectKeepAlbums)
            Toggle("Protect Recently Shared", isOn: $autoProtectRecentlyUsed)
            Button("Reset Manual Protections", role: .destructive) {
                showResetProtectionsDialog = true
            }
            .accessibilityLabel("Reset manual protections")
        } header: {
            Text("Protection Rules")
        } footer: {
            Text("Protected photos score 0 and are never suggested for deletion. "
                + "\u{201C}Recently shared\u{201D} means the photo actually went to another "
                + "app \u{2014} WhatsApp, Instagram, Mail \u{2026} \u{2014} in the last "
                + "\(AppConfig.recentUsageWindowMonths) months. Viewing or saving a copy "
                + "is not enough. Changing a rule rescans your library.")
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Monthly Cleanup Reminder", isOn: $notificationsEnabled)
        } header: {
            Text("Notifications")
        } footer: {
            Text("One reminder on the 1st of each month at 9:00 AM. Right now about "
                + "\(formattedBytes(library.reclaimableBytes)) of unused photos are "
                + "ready to clean.")
        }
    }

    private var photoAccessSection: some View {
        Section {
            LabeledContent("Status") {
                HStack(spacing: 6) {
                    Image(systemName: accessStatusSymbol)
                        .foregroundStyle(accessStatusColor)
                        .accessibilityHidden(true)
                    Text(accessStatusText)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Photo access status: \(accessStatusText)")

            switch library.authorizationStatus {
            case .limited:
                Button("Manage Selected Photos") {
                    library.presentLimitedLibraryPicker()
                }
                .accessibilityLabel("Manage which photos PhotoPulse can see")
                Button("Grant Full Access in Settings") {
                    openAppSettings()
                }
            case .denied, .restricted:
                Button("Open Settings to Allow Access") {
                    openAppSettings()
                }
            case .notDetermined:
                Button("Request Photo Access") {
                    Task { @MainActor in
                        await library.requestAccessAndScan()
                    }
                }
            case .authorized:
                EmptyView()
            @unknown default:
                EmptyView()
            }
        } header: {
            Text("Photo Access")
        } footer: {
            if library.hasLimitedAccess {
                Text("With limited access, PhotoPulse can only score the photos you "
                    + "have selected.")
            }
        }
    }

    private var dataSection: some View {
        Section {
            Button("Reset Tracking Data", role: .destructive) {
                showResetTrackingDialog = true
            }
            .accessibilityLabel("Reset all tracking data")
        } header: {
            Text("Data")
        } footer: {
            Text("All data stays on this device. Nothing is uploaded, synced, or "
                + "shared \u{2014} usage history, scores, and photo hashes live only "
                + "in PhotoPulse\u{2019}s local database.")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: appVersionText)
            DisclosureGroup("How Scoring Works", isExpanded: $isScoringExplainerExpanded) {
                VStack(alignment: .leading, spacing: 12) {
                    scoringRow(
                        symbol: "checkmark.shield",
                        text: "Protected photos \u{2014} favorites, \u{201C}Keep\u{201D} "
                            + "album members, anything shared to another app in the last "
                            + "\(AppConfig.recentUsageWindowMonths) months, or photos you "
                            + "protect manually \u{2014} always score 0 and are never suggested."
                    )
                    scoringRow(
                        symbol: "eye",
                        text: "Opening a photo logs a view, and saving a copy logs an export, "
                            + "but neither is enough to call it \u{201C}in use.\u{201D} Only sending "
                            + "it to another app \u{2014} WhatsApp, Instagram, Mail \u{2026} \u{2014} "
                            + "counts as real use, which is why In Use photos show where they "
                            + "were shared. That distinction separates a burst of near-duplicate "
                            + "shots you merely glanced at from the one you actually kept."
                    )
                    scoringRow(
                        symbol: "plus.circle",
                        text: "Everything else earns points: +20 if it is not a favorite, "
                            + "+15 if it was never edited, +20 if it is not in any album, "
                            + "and +15 if it is a screenshot."
                    )
                    scoringRow(
                        symbol: "clock",
                        text: "Age adds more: +10 after one year, +12 after two, "
                            + "+15 after three. Scores are capped at 100."
                    )
                    scoringRow(
                        symbol: "moon.zzz",
                        text: "Suggestions come from recency: photos never viewed, shared, or "
                            + "exported, and older than \(AppConfig.recentUsageWindowMonths) "
                            + "months, are Never Used. Photos only ever glanced at or saved "
                            + "\u{2014} or last shared to an app more than "
                            + "\(AppConfig.recentUsageWindowMonths) months ago \u{2014} are "
                            + "Probably Unused. Anything shared to an app recently, protected, "
                            + "or too new to judge counts as In Use."
                    )
                    scoringRow(
                        symbol: "arrow.down.circle",
                        text: "Within each list, larger files come first so cleaning up "
                            + "frees the most space."
                    )
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("About")
        } footer: {
            Text("Your photos never leave your phone. Everything is computed on-device.")
        }
    }

    private func scoringRow(symbol: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Notification toggle flow

    private func handleNotificationsToggle(_ isOn: Bool) {
        // Ignore the change we generate ourselves when reverting a denied enable.
        if isRevertingNotificationsToggle {
            isRevertingNotificationsToggle = false
            return
        }
        if isOn {
            Task { @MainActor in
                let granted = await NotificationScheduler.requestAuthorization()
                if granted {
                    NotificationScheduler.scheduleMonthlyReminder(
                        unusedBytes: library.reclaimableBytes
                    )
                } else {
                    NotificationScheduler.cancelMonthlyReminder()
                    isRevertingNotificationsToggle = true
                    notificationsEnabled = false
                    showNotificationsDeniedAlert = true
                }
            }
        } else {
            NotificationScheduler.cancelMonthlyReminder()
        }
    }

    // MARK: - Helpers

    private func rescan() {
        Task { @MainActor in
            await library.rescan()
        }
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    private var accessStatusText: String {
        switch library.authorizationStatus {
        case .authorized: return "Full Access"
        case .limited: return "Limited Access"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not Requested"
        @unknown default: return "Unknown"
        }
    }

    private var accessStatusSymbol: String {
        switch library.authorizationStatus {
        case .authorized: return "checkmark.circle.fill"
        case .limited: return "circle.lefthalf.filled"
        case .denied, .restricted: return "xmark.circle.fill"
        case .notDetermined: return "questionmark.circle"
        @unknown default: return "questionmark.circle"
        }
    }

    private var accessStatusColor: Color {
        switch library.authorizationStatus {
        case .authorized: return .green
        case .limited: return .orange
        case .denied, .restricted: return .red
        case .notDetermined: return .secondary
        @unknown default: return .secondary
        }
    }

    private var appVersionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        if let build = info?["CFBundleVersion"] as? String, build != version {
            return "\(version) (\(build))"
        }
        return version
    }
}
