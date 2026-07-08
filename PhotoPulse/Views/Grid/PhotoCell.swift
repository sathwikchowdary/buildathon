// PhotoCell.swift
// Grid cell showing a square thumbnail with score badge, media indicators, and
// usage captions. Also defines AssetThumbnailView, the shared PhotoKit thumbnail loader.

import SwiftUI
import Photos

// MARK: - Shared thumbnail loader

/// Loads a thumbnail for a PHAsset (looked up through LibraryModel) using a shared
/// caching image manager. Shows a gray placeholder while loading and cancels any
/// in-flight request when the view disappears. Reused by the grid, detail, and
/// review screens.
struct AssetThumbnailView: View {
    private let assetID: String
    private let targetSize: CGSize
    private let contentMode: ContentMode

    @Environment(LibraryModel.self) private var library
    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID?
    @State private var hasFullQualityImage = false

    private static let imageManager = PHCachingImageManager()

    init(assetID: String,
         targetSize: CGSize = CGSize(width: 300, height: 300),
         contentMode: ContentMode = .fill) {
        self.assetID = assetID
        self.targetSize = targetSize
        self.contentMode = contentMode
    }

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                } else {
                    Rectangle()
                        .fill(.quaternary)
                }
            }
            .clipped()
            .onAppear(perform: startRequest)
            .onDisappear(perform: cancelRequest)
            .onChange(of: assetID) { _, _ in
                cancelRequest()
                image = nil
                hasFullQualityImage = false
                startRequest()
            }
    }

    private func startRequest() {
        guard !hasFullQualityImage, requestID == nil else { return }
        guard let asset = library.asset(for: assetID) else { return }

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        options.version = .current

        let phContentMode: PHImageContentMode = (contentMode == .fill) ? .aspectFill : .aspectFit
        let id = Self.imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: phContentMode,
            options: options
        ) { result, info in
            // Opportunistic delivery may invoke this handler multiple times
            // (a degraded image first, then the final one) on the main thread.
            if let result {
                image = result
            }
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            if !isDegraded {
                hasFullQualityImage = true
                requestID = nil
            }
        }
        // If the final image was delivered synchronously (cached), don't keep a
        // stale request handle around.
        if !hasFullQualityImage {
            requestID = id
        }
    }

    private func cancelRequest() {
        if let requestID {
            Self.imageManager.cancelImageRequest(requestID)
            self.requestID = nil
        }
    }
}

// MARK: - Grid cell

/// One square cell in the photo grid: thumbnail, score badge (top-trailing),
/// video/favorite indicators (bottom-leading), selection checkmark, and
/// size / last-used captions below the image.
struct PhotoCell: View {
    private let asset: ScoredAsset
    private let isSelected: Bool
    private let selectionMode: Bool

    @Environment(LibraryModel.self) private var library

    init(asset: ScoredAsset, isSelected: Bool, selectionMode: Bool) {
        self.asset = asset
        self.isSelected = isSelected
        self.selectionMode = selectionMode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            thumbnail
            Text(formattedBytes(asset.fileSize))
                .font(.caption)
                .lineLimit(1)
            Text(lastUsedText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var thumbnail: some View {
        AssetThumbnailView(assetID: asset.id)
            .aspectRatio(1, contentMode: .fill)
            .clipped()
            .overlay(alignment: .topTrailing) {
                ScoreBadge(asset: asset)
                    .padding(4)
            }
            .overlay(alignment: .bottomLeading) {
                mediaIndicators
                    .padding(4)
            }
            .overlay(alignment: .bottomTrailing) {
                if selectionMode {
                    selectionCheckmark
                        .padding(4)
                }
            }
            .overlay {
                if selectionMode && isSelected {
                    Rectangle()
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
    }

    @ViewBuilder
    private var mediaIndicators: some View {
        HStack(spacing: 4) {
            if asset.isVideo {
                HStack(spacing: 3) {
                    Image(systemName: "video.fill")
                    if let duration = videoDurationText {
                        Text(duration)
                            .monospacedDigit()
                    }
                }
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.regularMaterial, in: Capsule())
            }
            if asset.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 2)
            }
        }
    }

    private var selectionCheckmark: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, Color.accentColor)
            .shadow(color: .black.opacity(0.4), radius: 2)
    }

    private var videoDurationText: String? {
        guard let phAsset = library.asset(for: asset.id), phAsset.duration > 0 else { return nil }
        return Self.durationFormatter.string(from: phAsset.duration)
    }

    /// Prefers "Shared → WhatsApp, Instagram" when a destination is known,
    /// otherwise falls back to a relative "Used 2 weeks ago" / "Never tracked".
    private var lastUsedText: String {
        let destinations = library.shareDestinations(for: asset.id)
        if !destinations.isEmpty {
            return "Shared → " + destinations.map(\.name).joined(separator: ", ")
        }
        if let lastUsed = asset.lastUsedAt {
            let relative = Self.relativeFormatter.localizedString(for: lastUsed, relativeTo: .now)
            return "Used \(relative)"
        }
        return "Never tracked"
    }

    private var accessibilityDescription: String {
        var parts: [String] = [asset.isVideo ? "Video" : "Photo"]
        parts.append(formattedBytes(asset.fileSize))
        parts.append(asset.isProtected ? "Protected" : "Cleanup score \(asset.score)")
        parts.append(lastUsedText)
        if asset.isFavorite { parts.append("Favorite") }
        return parts.joined(separator: ", ")
    }

    private static let durationFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.unitsStyle = .positional
        formatter.zeroFormattingBehavior = .pad
        return formatter
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()
}
