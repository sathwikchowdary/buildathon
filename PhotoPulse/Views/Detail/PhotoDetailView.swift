// PhotoDetailView.swift
// Full-screen zoomable photo viewer. Opening it logs a "view" event; sharing,
// saving a copy, and copying log "share"/"export" events.

import SwiftUI
import Photos

struct PhotoDetailView: View {
    private let assetID: String

    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var image: UIImage?
    @State private var zoom: CGFloat = 1
    @State private var steadyZoom: CGFloat = 1
    @State private var panOffset: CGSize = .zero
    @State private var steadyPanOffset: CGSize = .zero
    @State private var showingShareSheet = false
    @State private var actionMessage: String?
    @State private var deleteErrorMessage: String?

    init(assetID: String) {
        self.assetID = assetID
    }

    private var scoredAsset: ScoredAsset? {
        library.scoredAsset(for: assetID)
    }

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            if let image {
                zoomableImage(image)
            } else {
                ProgressView()
                    .controlSize(.large)
            }

            if scoredAsset?.isVideo == true {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 6)
                    .allowsHitTesting(false)
                    .accessibilityLabel("Video preview")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .safeAreaInset(edge: .bottom) { infoFooter }
        .task(id: assetID) {
            library.recordView(of: assetID)
            loadImage()
        }
        .sheet(isPresented: $showingShareSheet) {
            if let image {
                ActivityShareSheet(items: [image]) {
                    library.recordShare(of: assetID)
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
        .overlay(alignment: .top) {
            if let actionMessage {
                Text(actionMessage)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 8)
            }
        }
        .animation(.spring(duration: 0.3), value: actionMessage)
    }

    // MARK: Zoomable image

    private func zoomableImage(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .scaleEffect(zoom)
            .offset(panOffset)
            .gesture(magnification)
            .simultaneousGesture(zoom > 1 ? pan : nil)
            .onTapGesture(count: 2) {
                withAnimation(.spring(duration: 0.3)) {
                    if zoom > 1 {
                        resetZoom()
                    } else {
                        zoom = 2.5
                        steadyZoom = 2.5
                        // Zooming in is engagement too.
                        library.recordView(of: assetID)
                    }
                }
            }
            .accessibilityLabel(scoredAsset?.isVideo == true ? "Video frame" : "Photo")
            .accessibilityZoomAction { action in
                withAnimation(.spring(duration: 0.3)) {
                    switch action.direction {
                    case .zoomIn: zoom = min(6, zoom + 1); steadyZoom = zoom
                    case .zoomOut: zoom = max(1, zoom - 1); steadyZoom = zoom
                    }
                }
            }
    }

    private var magnification: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                zoom = min(max(steadyZoom * value.magnification, 1), 6)
            }
            .onEnded { _ in
                steadyZoom = zoom
                if zoom <= 1 {
                    withAnimation(.spring(duration: 0.25)) { resetZoom() }
                }
            }
    }

    private var pan: some Gesture {
        DragGesture()
            .onChanged { value in
                panOffset = CGSize(
                    width: steadyPanOffset.width + value.translation.width,
                    height: steadyPanOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                steadyPanOffset = panOffset
            }
    }

    private func resetZoom() {
        zoom = 1
        steadyZoom = 1
        panOffset = .zero
        steadyPanOffset = .zero
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showingShareSheet = true
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .disabled(image == nil)
            .accessibilityLabel("Share")
        }

        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    saveCopy()
                } label: {
                    Label("Save a Copy", systemImage: "square.and.arrow.down")
                }
                .disabled(image == nil)

                Button {
                    copyImage()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .disabled(image == nil)

                Divider()

                if library.isManuallyProtected(assetID) {
                    Button {
                        library.unprotect([assetID])
                        showTransient("Protection removed")
                    } label: {
                        Label("Remove Protection", systemImage: "shield.slash")
                    }
                } else {
                    Button {
                        library.protect([assetID])
                        Haptics.success()
                        showTransient("Protected forever")
                    } label: {
                        Label("Protect Forever", systemImage: "shield.fill")
                    }
                }

                Divider()

                Button(role: .destructive) {
                    deleteAsset()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More actions")
        }
    }

    // MARK: Info footer

    @ViewBuilder
    private var infoFooter: some View {
        if let asset = scoredAsset {
            HStack(spacing: 12) {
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
                    Text(created, format: .dateTime.day().month(.abbreviated).year())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private func lastUsedText(for asset: ScoredAsset) -> String {
        if let lastUsed = asset.lastUsedAt {
            return "Last used \(lastUsed.formatted(.relative(presentation: .named)))"
        }
        return "Never tracked"
    }

    // MARK: Actions

    private func loadImage() {
        guard let asset = library.asset(for: assetID) else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .none
        options.isNetworkAccessAllowed = true
        options.version = .current

        // Opportunistic delivery may call back multiple times (degraded first,
        // full-quality later); each callback arrives on the main thread.
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            options: options
        ) { result, _ in
            if let result {
                self.image = result
            }
        }
    }

    private func saveCopy() {
        guard let image else { return }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        library.recordExport(of: assetID)
        showTransient("Saved a copy to your library")
    }

    private func copyImage() {
        guard let image else { return }
        UIPasteboard.general.image = image
        library.recordExport(of: assetID)
        showTransient("Copied")
    }

    private func deleteAsset() {
        Task {
            do {
                _ = try await library.delete([assetID])
                dismiss()
            } catch {
                if (error as NSError).code != PHPhotosError.userCancelled.rawValue {
                    deleteErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func showTransient(_ message: String) {
        actionMessage = message
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if actionMessage == message {
                actionMessage = nil
            }
        }
    }
}

// MARK: - Share sheet

/// UIActivityViewController wrapper that reports completed shares so a
/// "share" usage event can be logged.
private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    let onCompleted: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in
            if completed {
                onCompleted()
            }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
