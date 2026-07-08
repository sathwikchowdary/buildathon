// SwipeReviewView.swift
// Tinder-style review mode over cleanup candidates: swipe left to stage a
// deletion, swipe right to protect forever, with undo and a final commit step.

import SwiftUI
import Photos

struct SwipeReviewView: View {
    @Environment(LibraryModel.self) private var library

    @State private var queue: [ScoredAsset] = []
    @State private var totalCount = 0
    @State private var stagedForDeletion: [ScoredAsset] = []
    @State private var history: [ReviewAction] = []
    @State private var hasLoadedQueue = false
    @State private var dragOffset: CGSize = .zero
    @State private var isPastThreshold = false
    @State private var isAnimatingSwipe = false
    @State private var isDeleting = false
    @State private var celebration: FreedBytes?
    @State private var deleteErrorMessage: String?

    private enum ReviewAction {
        case stageDelete(ScoredAsset)
        case protect(ScoredAsset)
    }

    private struct FreedBytes: Identifiable {
        let id = UUID()
        let bytes: Int64
    }

    private static let commitThreshold: CGFloat = 120

    private var stagedBytes: Int64 {
        stagedForDeletion.reduce(Int64(0)) { $0 + $1.fileSize }
    }

    var body: some View {
        VStack(spacing: 16) {
            if queue.isEmpty {
                emptyState
            } else {
                progressHeader
                cardStack
                    .padding(.horizontal, 24)
                actionBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !history.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        undoLast()
                    } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !stagedForDeletion.isEmpty {
                commitBar
            }
        }
        .task {
            guard !hasLoadedQueue else { return }
            hasLoadedQueue = true
            reloadQueue()
        }
        .onChange(of: library.isScanning) { _, scanning in
            // Pick up fresh suggestions once the initial/updated scan lands,
            // but never clobber an in-progress review session.
            if !scanning && queue.isEmpty && stagedForDeletion.isEmpty && history.isEmpty {
                reloadQueue()
            }
        }
        .fullScreenCover(item: $celebration) { freed in
            FreedSpaceCelebrationView(bytesFreed: freed.bytes) {
                celebration = nil
                if queue.isEmpty {
                    reloadQueue()
                }
            }
        }
        .alert("Couldn't Delete", isPresented: Binding(
            get: { deleteErrorMessage != nil },
            set: { if !$0 { deleteErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteErrorMessage ?? "")
        }
    }

    // MARK: States

    private var emptyState: some View {
        ContentUnavailableView {
            Label("All Caught Up", systemImage: "checkmark.circle")
        } description: {
            Text("No cleanup suggestions right now. New suggestions appear as photos age or the library changes.")
        } actions: {
            Button("Check Again") {
                reloadQueue()
            }
            .buttonStyle(.bordered)
        }
    }

    private var progressHeader: some View {
        VStack(spacing: 4) {
            Text("\(min(totalCount - queue.count + 1, totalCount)) of \(totalCount)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Text("Swipe left to delete · right to keep")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    // MARK: Card stack

    private var cardStack: some View {
        ZStack {
            ForEach(Array(queue.prefix(3).enumerated().reversed()), id: \.element.id) { index, asset in
                card(for: asset, stackIndex: index)
            }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func card(for asset: ScoredAsset, stackIndex: Int) -> some View {
        let isTop = stackIndex == 0

        reviewCard(for: asset)
            .scaleEffect(isTop ? 1 : 1 - 0.05 * CGFloat(stackIndex))
            .offset(y: isTop ? 0 : CGFloat(stackIndex) * 12)
            .offset(isTop ? dragOffset : .zero)
            .rotationEffect(isTop ? .degrees(Double(dragOffset.width) / 20) : .zero)
            .overlay {
                if isTop {
                    swipeStamps
                }
            }
            .gesture(isTop ? swipeGesture : nil)
            .animation(.spring(duration: 0.3), value: queue.first?.id)
            .zIndex(isTop ? 2 : 1)
    }

    private func reviewCard(for asset: ScoredAsset) -> some View {
        VStack(spacing: 0) {
            AssetThumbnailView(
                assetID: asset.id,
                targetSize: CGSize(width: 700, height: 700),
                contentMode: .fill
            )
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .clipped()

            HStack(spacing: 10) {
                ScoreBadge(asset: asset)
                VStack(alignment: .leading, spacing: 2) {
                    Text(formattedBytes(asset.fileSize))
                        .font(.subheadline.weight(.semibold))
                    Text(lastUsedText(for: asset))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let created = asset.creationDate {
                    Text(created, format: .dateTime.month(.abbreviated).year())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(.background.secondary)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Review card: \(asset.isVideo ? "video" : "photo"), \(formattedBytes(asset.fileSize)), \(lastUsedText(for: asset))")
    }

    private var swipeStamps: some View {
        ZStack {
            stamp(text: "DELETE", color: .red, rotation: -14)
                .opacity(dragOffset.width < 0 ? min(1, Double(-dragOffset.width) / Double(Self.commitThreshold)) : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(24)
            stamp(text: "KEEP", color: .green, rotation: 14)
                .opacity(dragOffset.width > 0 ? min(1, Double(dragOffset.width) / Double(Self.commitThreshold)) : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(24)
        }
        .allowsHitTesting(false)
    }

    private func stamp(text: String, color: Color, rotation: Double) -> some View {
        Text(text)
            .font(.title2.weight(.heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(color, lineWidth: 3)
            }
            .rotationEffect(.degrees(rotation))
    }

    // MARK: Gesture

    private var swipeGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                dragOffset = value.translation
                let pastThreshold = abs(value.translation.width) > Self.commitThreshold
                if pastThreshold != isPastThreshold {
                    isPastThreshold = pastThreshold
                    if pastThreshold {
                        Haptics.impact(.light)
                    }
                }
            }
            .onEnded { value in
                defer { isPastThreshold = false }
                if value.translation.width < -Self.commitThreshold {
                    swipeTopCard(toDelete: true)
                } else if value.translation.width > Self.commitThreshold {
                    swipeTopCard(toDelete: false)
                } else {
                    withAnimation(.spring(duration: 0.3)) {
                        dragOffset = .zero
                    }
                }
            }
    }

    // MARK: Action bar

    private var actionBar: some View {
        HStack(spacing: 44) {
            Button {
                swipeTopCard(toDelete: true)
            } label: {
                Image(systemName: "xmark")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.red)
                    .frame(width: 58, height: 58)
                    .background(.background.secondary, in: Circle())
                    .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
            }
            .accessibilityLabel("Stage for deletion")

            Button {
                swipeTopCard(toDelete: false)
            } label: {
                Image(systemName: "shield.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.green)
                    .frame(width: 58, height: 58)
                    .background(.background.secondary, in: Circle())
                    .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
            }
            .accessibilityLabel("Protect forever")
        }
        .padding(.bottom, 6)
    }

    private var commitBar: some View {
        VStack(spacing: 6) {
            Button {
                commitDeletions()
            } label: {
                if isDeleting {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Delete \(stagedForDeletion.count) (\(formattedBytes(stagedBytes)))")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(isDeleting)

            Text("Deleted photos stay in Recently Deleted for 30 days.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: Logic

    private func reloadQueue() {
        queue = library.reviewQueue()
        totalCount = queue.count
        stagedForDeletion = []
        history = []
        dragOffset = .zero
    }

    private func swipeTopCard(toDelete: Bool) {
        guard !isAnimatingSwipe, let top = queue.first else { return }
        isAnimatingSwipe = true

        withAnimation(.spring(duration: 0.3)) {
            dragOffset = CGSize(width: toDelete ? -600 : 600, height: -40)
        }

        if toDelete {
            stagedForDeletion.append(top)
            history.append(.stageDelete(top))
            Haptics.warning()
        } else {
            library.protect([top.id])
            history.append(.protect(top))
            Haptics.success()
        }

        Task {
            try? await Task.sleep(for: .milliseconds(180))
            // The queue may have been reloaded mid-flight — only drop the card we swiped.
            if queue.first?.id == top.id {
                queue.removeFirst()
            }
            dragOffset = .zero
            isAnimatingSwipe = false
        }
    }

    private func undoLast() {
        guard let last = history.popLast() else { return }
        switch last {
        case .stageDelete(let asset):
            stagedForDeletion.removeAll { $0.id == asset.id }
            queue.insert(asset, at: 0)
        case .protect(let asset):
            library.unprotect([asset.id])
            queue.insert(asset, at: 0)
        }
        Haptics.selection()
    }

    private func commitDeletions() {
        guard !stagedForDeletion.isEmpty, !isDeleting else { return }
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                let freed = try await library.delete(stagedForDeletion.map(\.id))
                stagedForDeletion = []
                history = []
                celebration = FreedBytes(bytes: freed)
            } catch {
                if (error as NSError).code != PHPhotosError.userCancelled.rawValue {
                    deleteErrorMessage = error.localizedDescription
                }
            }
        }
    }

    /// Prefers "Shared → WhatsApp, Instagram" when a destination is known,
    /// otherwise falls back to a relative "Used 2 weeks ago" / "Never tracked".
    private func lastUsedText(for asset: ScoredAsset) -> String {
        let destinations = library.shareDestinations(for: asset.id)
        if !destinations.isEmpty {
            return "Shared → " + destinations.map(\.name).joined(separator: ", ")
        }
        if let lastUsed = asset.lastUsedAt {
            return "Used \(lastUsed.formatted(.relative(presentation: .named)))"
        }
        return "Never tracked"
    }
}
