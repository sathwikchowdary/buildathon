// Root navigation: shows onboarding until completed, then the four-tab main UI.
// Kicks off the initial library scan and hash indexing when the main UI appears.

import SwiftUI

struct RootView: View {
    @AppStorage(SettingsKeys.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @Environment(LibraryModel.self) private var library
    @State private var hasStartedInitialScan = false

    var body: some View {
        if hasCompletedOnboarding {
            mainTabs
        } else {
            OnboardingView()
        }
    }

    private var mainTabs: some View {
        TabView {
            NavigationStack {
                DashboardView()
            }
            .tabItem {
                Label("Dashboard", systemImage: "chart.pie")
            }

            NavigationStack {
                SwipeReviewView()
            }
            .tabItem {
                Label("Review", systemImage: "hand.draw")
            }

            NavigationStack {
                MonthlyReportView()
            }
            .tabItem {
                Label("Report", systemImage: "calendar")
            }

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("Settings", systemImage: "gearshape")
            }
        }
        .task {
            // Runs once per app launch when the main UI first appears (including
            // immediately after onboarding completes in the same session).
            guard !hasStartedInitialScan else { return }
            hasStartedInitialScan = true
            await library.requestAccessAndScan()
            await library.buildHashIndex(maxAssets: 5000)
        }
    }
}
