// Three-page visual-first onboarding: animated gradient photo mosaics carry the
// story, copy is one line per page, ending in the photo-access permission step.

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
                OnboardingPage(
                    title: "Most Photos Are Never Opened Again",
                    captionIcon: "externaldrive.fill",
                    caption: "They still take up gigabytes."
                ) {
                    MosaicVisual()
                }
                .tag(0)

                OnboardingPage(
                    title: "PhotoPulse Learns What You Use",
                    captionIcon: "lock.fill",
                    caption: "Your photos never leave your phone — everything runs on-device."
                ) {
                    TrackingVisual()
                }
                .tag(1)

                OnboardingPage(
                    title: "Grant Photo Access",
                    captionIcon: "clock.arrow.circlepath",
                    caption: "Deletions need your OK — recoverable for 30 days."
                ) {
                    AccessVisual()
                }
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

// MARK: - Page scaffold

/// One onboarding page: a dominant visual, a short title, and at most one caption line.
private struct OnboardingPage<Visual: View>: View {
    let title: String
    let captionIcon: String?
    let caption: String?
    private let visual: Visual

    init(
        title: String,
        captionIcon: String? = nil,
        caption: String? = nil,
        @ViewBuilder visual: () -> Visual
    ) {
        self.title = title
        self.captionIcon = captionIcon
        self.caption = caption
        self.visual = visual()
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)

            visual
                .padding(.horizontal, 34)

            Spacer(minLength: 24)

            Text(title)
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
                .padding(.horizontal, 32)

            if let caption {
                HStack(spacing: 6) {
                    if let captionIcon {
                        Image(systemName: captionIcon)
                            .accessibilityHidden(true)
                    }
                    Text(caption)
                        .multilineTextAlignment(.center)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, 10)
                .padding(.horizontal, 40)
            }

            Spacer(minLength: 28)
        }
    }
}

// MARK: - Shared visual building blocks

/// Placeholder photo: a gradient tile standing in for a library picture.
private struct PhotoTile: View {
    let gradient: [Color]
    var dimmed = false
    var corner: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
            .aspectRatio(1, contentMode: .fit)
            .saturation(dimmed ? 0.15 : 1)
            .opacity(dimmed ? 0.3 : 1)
    }
}

private enum TilePalette {
    private static let gradients: [[Color]] = [
        [.orange, .pink], [.cyan, .blue], [.mint, .green], [.yellow, .orange],
        [.purple, .indigo], [.teal, .cyan], [.pink, .red], [.blue, .purple],
        [.green, .teal], [.red, .orange], [.indigo, .blue], [.orange, .yellow],
        [.pink, .purple], [.cyan, .teal], [.blue, .indigo], [.green, .mint],
    ]

    static func gradient(at index: Int) -> [Color] {
        gradients[index % gradients.count]
    }
}

/// Tiny circular event badge (view / share / save / protect).
private struct EventDot: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(color.gradient, in: Circle())
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }
}

// MARK: - Page 1 visual: the mosaic

/// A 4×4 photo mosaic where only three tiles are “alive” — the few photos the
/// user actually revisits. The rest sit dimmed, quietly taking up space.
private struct MosaicVisual: View {
    @State private var shown = false

    private static let aliveBadges: [Int: (symbol: String, color: Color)] = [
        1: ("heart.fill", .pink),
        6: ("eye.fill", .blue),
        12: ("square.and.arrow.up.fill", .green),
    ]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4), spacing: 9) {
            ForEach(0..<16, id: \.self) { index in
                let badge = Self.aliveBadges[index]
                PhotoTile(gradient: TilePalette.gradient(at: index), dimmed: badge == nil)
                    .overlay(alignment: .bottomTrailing) {
                        if let badge {
                            EventDot(symbol: badge.symbol, color: badge.color)
                                .padding(4)
                        }
                    }
                    .shadow(
                        color: badge == nil ? .clear : TilePalette.gradient(at: index)[0].opacity(0.5),
                        radius: 9
                    )
                    .scaleEffect(shown ? 1 : 0.6)
                    .opacity(shown ? 1 : 0)
                    .animation(.spring(duration: 0.45).delay(Double(index) * 0.04), value: shown)
            }
        }
        .onAppear { shown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A grid of sixteen photos where only three are highlighted as used")
    }
}

// MARK: - Page 2 visual: tracked events orbiting a photo

/// One photo with view / share / save chips popping in around it, ending in a
/// “Protected” chip — usage makes photos safe.
private struct TrackingVisual: View {
    @State private var shown = false

    var body: some View {
        ZStack {
            PhotoTile(gradient: [.orange, .pink], corner: 22)
                .frame(width: 160, height: 160)
                .shadow(color: .orange.opacity(0.38), radius: 16, y: 8)
                .scaleEffect(shown ? 1 : 0.8)
                .opacity(shown ? 1 : 0)
                .animation(.spring(duration: 0.5), value: shown)

            floatingChip("eye.fill", .blue, "Viewed",
                         offset: CGSize(width: -92, height: -66), delay: 0.25)
            floatingChip("square.and.arrow.up.fill", .indigo, "Shared",
                         offset: CGSize(width: 96, height: -28), delay: 0.45)
            floatingChip("square.and.arrow.down.fill", .teal, "Saved",
                         offset: CGSize(width: -84, height: 52), delay: 0.65)
            floatingChip("checkmark.shield.fill", .green, "Protected",
                         offset: CGSize(width: 60, height: 84), delay: 0.9)
        }
        .frame(height: 260)
        .onAppear { shown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Views, shares, and saves are tracked, so photos you use stay protected")
    }

    private func floatingChip(
        _ symbol: String, _ color: Color, _ label: String,
        offset: CGSize, delay: Double
    ) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(color.gradient, in: Circle())
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
        .offset(offset)
        .scaleEffect(shown ? 1 : 0.5)
        .opacity(shown ? 1 : 0)
        .animation(.spring(duration: 0.5).delay(delay), value: shown)
    }
}

// MARK: - Page 3 visual: clean pile vs. keep pile

/// Two fanned photo stacks: a faded pile headed for cleanup and a vivid pile
/// kept safe under a shield.
private struct AccessVisual: View {
    @State private var shown = false

    var body: some View {
        HStack(spacing: 34) {
            pile(
                gradients: [[.gray, Color(.systemGray3)], [Color(.systemGray2), .gray], [.gray, Color(.systemGray4)]],
                faded: true, symbol: "trash.fill", color: .red, label: "Clean",
                rotation: -4, delay: 0.15
            )
            pile(
                gradients: [TilePalette.gradient(at: 2), TilePalette.gradient(at: 7), TilePalette.gradient(at: 0)],
                faded: false, symbol: "checkmark.shield.fill", color: .green, label: "Keep",
                rotation: 4, delay: 0.35
            )
        }
        .onAppear { shown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Unused photos go to cleanup, photos you use are kept safe")
    }

    private func pile(
        gradients: [[Color]], faded: Bool, symbol: String, color: Color,
        label: String, rotation: Double, delay: Double
    ) -> some View {
        VStack(spacing: 20) {
            ZStack {
                PhotoTile(gradient: gradients[0])
                    .frame(width: 92)
                    .rotationEffect(.degrees(-9))
                    .offset(x: -11, y: 6)
                PhotoTile(gradient: gradients[1])
                    .frame(width: 92)
                    .rotationEffect(.degrees(8))
                    .offset(x: 11, y: 2)
                PhotoTile(gradient: gradients[2])
                    .frame(width: 102)
                    .rotationEffect(.degrees(rotation))
                    .shadow(color: .black.opacity(faded ? 0.1 : 0.2), radius: 8, y: 4)
                    .overlay(alignment: .bottom) {
                        Image(systemName: symbol)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(color.gradient, in: Circle())
                            .shadow(color: color.opacity(0.5), radius: 7, y: 3)
                            .offset(y: 17)
                    }
            }
            .opacity(faded ? 0.55 : 1)

            Text(label)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(faded ? Color.secondary : Color.primary)
        }
        .scaleEffect(shown ? 1 : 0.7)
        .opacity(shown ? 1 : 0)
        .animation(.spring(duration: 0.55).delay(delay), value: shown)
    }
}
