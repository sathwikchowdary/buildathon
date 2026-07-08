// PhotoGridView.swift
// Filterable, month-grouped photo grid with score badges, multi-select deletion,
// and long-press protection actions.

import SwiftUI
import Photos

struct PhotoGridView: View {
    private let title: String

    @Environment(LibraryModel.self) private var library
    @State private var filter: GridFilter
    @State private var selectionMode = false
    @State private var selectedIDs: Set<String> = []
    @State private var isDeleting = false
    @State private var celebration: FreedBytes?
    @State private var deleteErrorMessage: String?

    /// Identifiable wrapper so freed bytes can drive `fullScreenCover(item:)`.
    private struct FreedBytes: Identifiable {
        let id = UUID()
        let bytes: Int64
    }

    init(filter: GridFilter, title: String) {
        self.title = title
        _filter = State(initialValue: filter)
    }

    private var filteredAssets: [ScoredAsset] {
        library.assets(matching: filter)
    }

    private var selectedBytes: Int64 {
        filteredAssets.reduce(Int64(0)) { $0 + (selectedIDs.contains($1.id) ? $1.fileSize : 0) }
    }

    var body: some View {
        ScrollView {
            filterBar
                .padding(.horizontal)
                .padding(.top, 8)

            let assets = filteredAssets
            if assets.isEmpty {
                ContentUnavailableView(
                    "No Photos Match",
                    systemImage: "photo.on.rectangle.angled",
                    description: Text("Try clearing a filter, or rescan from the dashboard.")
                )
                .padding(.top, 60)
            } else {
                monthGroups(for: assets)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: String.self) { assetID in
            PhotoDetailView(assetID: assetID)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(selectionMode ? "Cancel" : "Select") {
                    selectionMode.toggle()
                    selectedIDs.removeAll()
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selectionMode {
                deleteBar
            }
        }
        .fullScreenCover(item: $celebration) { freed in
            FreedSpaceCelebrationView(bytesFreed: freed.bytes) {
                celebration = nil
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

    // MARK: Filter bar

    private var filterBar: some View {
        VStack(spacing: 10) {
            Picker("Media type", selection: $filter.mediaType) {
                ForEach(MediaTypeFilter.allCases) { type in
                    Text(type.title).tag(type)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Menu {
                    Button("All Months") { filter.monthStart = nil }
                    Divider()
                    ForEach(library.availableMonths(), id: \.self) { month in
                        Button(Self.monthTitleFormatter.string(from: month)) {
                            filter.monthStart = month
                        }
                    }
                } label: {
                    filterChip(
                        text: filter.monthStart.map(Self.monthTitleFormatter.string(from:)) ?? "All Months",
                        systemImage: "calendar"
                    )
                }

                Menu {
                    Button("All Scores") { filter.bucket = nil }
                    Divider()
                    ForEach(CleanupBucket.allCases) { bucket in
                        Button(bucket.title) { filter.bucket = bucket }
                    }
                } label: {
                    filterChip(
                        text: filter.bucket?.title ?? "All Scores",
                        systemImage: "gauge.with.needle"
                    )
                }

                Spacer()
            }
        }
    }

    private func filterChip(text: String, systemImage: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
            Text(text)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2)
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.background.secondary, in: Capsule())
    }

    // MARK: Grid

    private static let columns = [GridItem(.adaptive(minimum: 110), spacing: 2)]

    private func monthGroups(for assets: [ScoredAsset]) -> some View {
        LazyVStack(alignment: .leading, spacing: 18, pinnedViews: []) {
            ForEach(library.groupedByMonth(assets), id: \.monthStart) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(monthHeaderTitle(for: group.monthStart))
                        .font(.headline)
                        .padding(.horizontal)

                    LazyVGrid(columns: Self.columns, spacing: 10) {
                        ForEach(group.assets) { asset in
                            cell(for: asset)
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func cell(for asset: ScoredAsset) -> some View {
        let content = PhotoCell(
            asset: asset,
            isSelected: selectedIDs.contains(asset.id),
            selectionMode: selectionMode
        )

        Group {
            if selectionMode {
                Button {
                    toggleSelection(of: asset.id)
                } label: {
                    content
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink(value: asset.id) {
                    content
                }
                .buttonStyle(.plain)
            }
        }
        .contextMenu {
            if library.isManuallyProtected(asset.id) {
                Button {
                    library.unprotect([asset.id])
                } label: {
                    Label("Remove Protection", systemImage: "shield.slash")
                }
            } else {
                Button {
                    library.protect([asset.id])
                    Haptics.success()
                } label: {
                    Label("Protect Forever", systemImage: "shield.fill")
                }
            }
            Button(role: .destructive) {
                deleteAssets(with: [asset.id])
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func toggleSelection(of id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
        Haptics.selection()
    }

    // MARK: Deletion

    private var deleteBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(selectedIDs.count) selected")
                    .font(.subheadline.weight(.semibold))
                Text(formattedBytes(selectedBytes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                deleteAssets(with: Array(selectedIDs))
            } label: {
                if isDeleting {
                    ProgressView()
                } else {
                    Label("Delete Selected", systemImage: "trash")
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(selectedIDs.isEmpty || isDeleting)
        }
        .padding()
        .background(.bar)
    }

    private func deleteAssets(with ids: [String]) {
        guard !ids.isEmpty, !isDeleting else { return }
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                let freed = try await library.delete(ids)
                selectedIDs.subtract(ids)
                selectionMode = false
                celebration = FreedBytes(bytes: freed)
            } catch {
                // The user backing out of the system confirmation is not an error.
                if (error as NSError).code != PHPhotosError.userCancelled.rawValue {
                    deleteErrorMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: Helpers

    private func monthHeaderTitle(for monthStart: Date) -> String {
        monthStart == .distantPast ? "Unknown Date" : Self.monthTitleFormatter.string(from: monthStart)
    }

    private static let monthTitleFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }()
}
