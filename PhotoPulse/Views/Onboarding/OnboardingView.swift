// Three-page onboarding flow: the storage problem, how usage tracking works
// (with the on-device privacy promise), and the photo-access permission step.

import SwiftUI

struct OnboardingView: View {
    @AppStorage(SettingsKeys.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @Environment(LibraryModel.self) private var library

    @State private var selection = 0
    @State private var isRequestingAccess = false

    private static let lastPageIndex = 2

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selection) {
                storageProblemPage
                    .tag(0)
                trackingPage
                    .tag(1)
                accessPage
                    .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            controls
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .padding(.top, 8)
        }
        .background(Color(.systemBackground))
    }

    // MARK: - Pages

    private var storageProblemPage: some View {
        OnboardingPage(
            systemImage: "photo.stack",
            iconTint: .orange,
            title: "Your Library Is Full of Photos You Never Look At",
            subtitle: "Duplicates, old screenshots, and forgotten shots quietly eat "
                + "gigabytes of storage. Most of us actually revisit only a tiny "
                + "fraction of what we capture."
        ) {
            HStack(spacing: 20) {
                OnboardingStatBubble(value: "1,000s", caption: "photos kept")
                OnboardingStatBubble(value: "~5%", caption: "ever reopened")
                OnboardingStatBubble(value: "GBs", caption: "reclaimable")
            }
            .padding(.top, 4)
        }
    }

    private var trackingPage: some View {
        OnboardingPage(
            systemImage: "chart.line.uptrend.xyaxis",
            iconTint: .blue,
            title: "PhotoPulse Learns What You Actually Use",
            subtitle: "Every view, share, and export you make inside PhotoPulse is "
                + "remembered. Photos you keep coming back to are protected; the "
                + "rest surface as cleanup suggestions."
        ) {
            VStack(alignment: .leading, spacing: 14) {
                OnboardingFeatureRow(
                    systemImage: "eye",
                    text: "Opening a photo counts as using it"
                )
                OnboardingFeatureRow(
                    systemImage: "square.and.arrow.up",
                    text: "Shares and exports are tracked too"
                )
                OnboardingFeatureRow(
                    systemImage: "checkmark.shield",
                    text: "Favorites and \u{201C}Keep\u{201D} albums are always safe"
                )
            }

            privacyPromise
                .padding(.top, 8)
        }
    }

    private var accessPage: some View {
        OnboardingPage(
            systemImage: "photo.badge.checkmark",
            iconTint: .green,
            title: "Grant Photo Access",
            subtitle: "PhotoPulse needs to read your library to score unused photos. "
                + "Nothing is ever deleted without your explicit confirmation, and "
                + "deleted photos stay in Recently Deleted for 30 days."
        ) {
            privacyPromise
                .padding(.top, 4)
        }
    }

    private var privacyPromise: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.title2)
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text("Your photos never leave your phone. Everything is computed on-device.")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Bottom controls

    @ViewBuilder
    private var controls: some View {
        if selection < Self.lastPageIndex {
            VStack(spacing: 10) {
                Button {
                    withAnimation {
                        selection += 1
                    }
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityLabel("Continue to next page")

                Button("Skip") {
                    withAnimation {
                        selection = Self.lastPageIndex
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Skip to photo access step")
            }
        } else {
            VStack(spacing: 10) {
                Button {
                    requestAccessAndFinish()
                } label: {
                    Group {
                        if isRequestingAccess {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text("Allow Photo Access")
                                .font(.headline)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isRequestingAccess)
                .accessibilityLabel("Allow photo access and start scanning")

                Button("Set Up Later") {
                    hasCompletedOnboarding = true
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .disabled(isRequestingAccess)
                .accessibilityLabel("Skip photo access for now")
            }
        }
    }

    private func requestAccessAndFinish() {
        guard !isRequestingAccess else { return }
        isRequestingAccess = true
        Task { @MainActor in
            await library.requestAccessAndScan()
            isRequestingAccess = false
            // Complete onboarding even if access was denied; the dashboard shows
            // a denied state with a link to Settings.
            hasCompletedOnboarding = true
        }
    }
}

// MARK: - Page building blocks

/// One onboarding page: hero SF Symbol, title, subtitle, and optional extras.
private struct OnboardingPage<Extra: View>: View {
    let systemImage: String
    let iconTint: Color
    let title: String
    let subtitle: String
    private let extra: Extra

    init(
        systemImage: String,
        iconTint: Color,
        title: String,
        subtitle: String,
        @ViewBuilder extra: () -> Extra
    ) {
        self.systemImage = systemImage
        self.iconTint = iconTint
        self.title = title
        self.subtitle = subtitle
        self.extra = extra()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Spacer(minLength: 32)

                Image(systemName: systemImage)
                    .font(.system(size: 76, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(iconTint)
                    .padding(28)
                    .background(
                        Circle()
                            .fill(iconTint.opacity(0.12))
                    )
                    .accessibilityHidden(true)

                Text(title)
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                extra

                Spacer(minLength: 48)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// Small labeled statistic bubble used on the storage-problem page.
private struct OnboardingStatBubble: View {
    let value: String
    let caption: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Icon + text row used on the tracking-explanation page.
private struct OnboardingFeatureRow: View {
    let systemImage: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.blue)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
