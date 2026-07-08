// DashboardView.swift
// Cleanup dashboard: storage summary, access-state banners, and the three
// cleanup-bucket sections that lead into the filtered photo grid.

import SwiftUI
import Photos

struct DashboardView: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                switch library.authorizationStatus {
                case .denied, .restricted:
                    accessDeniedState
                case .notDetermined:
                    accessNotDeterminedState
                default:
                    dashboardContent
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .navigationTitle("PhotoPulse")
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await library.rescan()
        }
    }

    // MARK: Main content

    @ViewBuilder
    private var dashboardContent: some View {
        StorageSummaryHeader(
            totalBytes: library.totalLibraryBytes,
            reclaimableBytes: library.reclaimableBytes,
            assetCount: library.totalAssetCount
        )

        if library.isScanning {
            scanningCard
        }

        if library.hasLimitedAccess {
            limitedAccessBanner
        }

        if !library.isScanning && library.totalAssetCount == 0 {
            ContentUnavailableView(
                "No Photos Found",
                systemImage: "photo.on.rectangle.angled",
                description: Text("Once your library has photos, PhotoPulse will score them here.")
            )
            .padding(.top, 40)
        } else {
            bucketSections
        }

        Label("Deleted photos go to Recently Deleted and can be recovered for 30 days.",
              systemImage: "clock.arrow.circlepath")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }

    private var bucketSections: some View {
        VStack(spacing: 10) {
            ForEach(CleanupBucket.allCases) { bucket in
                NavigationLink {
                    PhotoGridView(filter: GridFilter(bucket: bucket), title: bucket.title)
                } label: {
                    bucketRow(for: bucket)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func bucketRow(for bucket: CleanupBucket) -> some View {
        let assets = library.assets(in: bucket)
        let totalSize = assets.reduce(Int64(0)) { $0 + $1.fileSize }

        return HStack(spacing: 14) {
            Image(systemName: bucket.systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(color(for: bucket).gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(bucket.title)
                    .font(.headline)
                Text("\(assets.count) items · \(formattedBytes(totalSize))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the \(bucket.title) photo grid")
    }

    private func color(for bucket: CleanupBucket) -> Color {
        switch bucket {
        case .safeToDelete: .red
        case .probablyUnused: .orange
        case .inUse: .green
        }
    }

    // MARK: Status banners & states

    private var scanningCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Scanning your library…", systemImage: "sparkle.magnifyingglass")
                .font(.subheadline.weight(.medium))
            ProgressView(value: library.scanProgress)
                .tint(.accentColor)
            Text("Scores are computed on-device and cached — the first scan is the slowest.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var limitedAccessBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text("Limited photo access")
                    .font(.subheadline.weight(.semibold))
                Text("PhotoPulse only sees the photos you selected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Manage") {
                library.presentLimitedLibraryPicker()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var accessDeniedState: some View {
        ContentUnavailableView {
            Label("Photo Access Needed", systemImage: "lock.shield")
        } description: {
            Text("PhotoPulse can't scan your library without permission. Everything stays on your phone — nothing is uploaded.")
        } actions: {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.top, 60)
    }

    private var accessNotDeterminedState: some View {
        ContentUnavailableView {
            Label("Ready to Scan", systemImage: "sparkle.magnifyingglass")
        } description: {
            Text("Grant photo access and PhotoPulse will find the photos you no longer use.")
        } actions: {
            Button("Allow Photo Access") {
                Task { await library.requestAccessAndScan() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.top, 60)
    }
}
