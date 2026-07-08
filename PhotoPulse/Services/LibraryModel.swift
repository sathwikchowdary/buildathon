//  LibraryModel.swift
//  The app-wide @Observable state object: scans and scores the photo library off
//  the main actor, tracks usage, manages protection, deletion, and the hash index.

import Foundation
import Observation
import os
import Photos
import SwiftData
import UIKit

private let logger = Logger(subsystem: "com.photopulse.app", category: "LibraryModel")

/// Snapshot produced by a background scan. `PHAsset` instances are immutable,
/// thread-safe fetch snapshots, hence `@unchecked Sendable`.
private struct ScanResult: @unchecked Sendable {
    let scoredAssets: [ScoredAsset]
    let assetsByID: [String: PHAsset]
    let manualProtectionIDs: Set<String>
    let totalLibraryBytes: Int64
    let reclaimableBytes: Int64
}

/// Small NSObject helper that forwards `PHPhotoLibraryChangeObserver` callbacks
/// (delivered on an arbitrary queue) into a Sendable closure. Registers itself on
/// init and unregisters on deinit.
private final class PhotoLibraryChangeForwarder: NSObject, PHPhotoLibraryChangeObserver {
    private let onChange: @Sendable () -> Void

    init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    deinit {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        onChange()
    }
}

@MainActor
@Observable
final class LibraryModel {

    // MARK: Observable state

    var authorizationStatus: PHAuthorizationStatus
    var isScanning: Bool = false
    var scanProgress: Double = 0.0
    var scoredAssets: [ScoredAsset] = []
    var totalLibraryBytes: Int64 = 0
    var reclaimableBytes: Int64 = 0

    var totalAssetCount: Int { scoredAssets.count }
    var hasLimitedAccess: Bool { authorizationStatus == .limited }

    // MARK: Private state

    @ObservationIgnored private let modelContainer: ModelContainer
    @ObservationIgnored private let photoService = PhotoLibraryService()
    @ObservationIgnored private var assetsByID: [String: PHAsset] = [:]
    @ObservationIgnored private var scoredIndexByID: [String: Int] = [:]
    @ObservationIgnored private var manualProtectionIDs: Set<String> = []
    @ObservationIgnored private var changeForwarder: PhotoLibraryChangeForwarder?
    @ObservationIgnored private var isBuildingHashIndex = false

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        self.authorizationStatus = PhotoLibraryService.currentAuthorizationStatus()
        let records = (try? modelContainer.mainContext.fetch(FetchDescriptor<ProtectedAssetRecord>())) ?? []
        self.manualProtectionIDs = Set(records.filter { $0.reason == .manual }.map(\.assetLocalIdentifier))
    }

    // MARK: - Lifecycle

    func requestAccessAndScan() async {
        let status = await PhotoLibraryService.requestAuthorization()
        authorizationStatus = status
        if status == .authorized || status == .limited {
            await rescan()
        }
    }

    func rescan() async {
        guard !isScanning else { return }

        authorizationStatus = PhotoLibraryService.currentAuthorizationStatus()
        guard authorizationStatus == .authorized || authorizationStatus == .limited else {
            scoredAssets = []
            assetsByID = [:]
            scoredIndexByID = [:]
            totalLibraryBytes = 0
            reclaimableBytes = 0
            scanProgress = 0
            return
        }

        isScanning = true
        scanProgress = 0
        defer { isScanning = false }

        let settings = ScoringEngine.Settings.fromUserDefaults()
        let container = modelContainer
        let service = photoService

        let result = await Self.performScan(container: container, service: service, settings: settings) { [weak self] progress in
            Task { @MainActor [weak self] in
                guard let self, self.isScanning else { return }
                self.scanProgress = progress
            }
        }

        scoredAssets = result.scoredAssets
        assetsByID = result.assetsByID
        manualProtectionIDs = result.manualProtectionIDs
        totalLibraryBytes = result.totalLibraryBytes
        reclaimableBytes = result.reclaimableBytes
        rebuildIndex()
        scanProgress = 1.0
    }

    func startObservingLibraryChanges() {
        guard changeForwarder == nil else { return }
        changeForwarder = PhotoLibraryChangeForwarder { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isScanning else { return } // naive debounce
                await self.rescan()
            }
        }
    }

    func presentLimitedLibraryPicker() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first,
              var top = window.rootViewController else {
            logger.error("No window available to present the limited library picker.")
            return
        }
        while let presented = top.presentedViewController {
            top = presented
        }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top)
    }

    // MARK: - Lookup

    func asset(for id: String) -> PHAsset? {
        assetsByID[id]
    }

    func scoredAsset(for id: String) -> ScoredAsset? {
        guard let index = scoredIndexByID[id], scoredAssets.indices.contains(index) else { return nil }
        return scoredAssets[index]
    }

    // MARK: - Derived collections

    func assets(in bucket: CleanupBucket) -> [ScoredAsset] {
        scoredAssets.filter { $0.bucket == bucket }
    }

    func assets(matching filter: GridFilter) -> [ScoredAsset] {
        scoredAssets.filter { asset in
            if let monthStart = filter.monthStart {
                let assetMonth = asset.creationDate.map { Self.startOfMonth(for: $0) } ?? .distantPast
                guard assetMonth == monthStart else { return false }
            }
            switch filter.mediaType {
            case .all:
                break
            case .photos:
                guard !asset.isVideo else { return false }
            case .videos:
                guard asset.isVideo else { return false }
            case .screenshots:
                guard asset.isScreenshot else { return false }
            }
            if let bucket = filter.bucket {
                guard asset.bucket == bucket else { return false }
            }
            return true
        }
    }

    func availableMonths() -> [Date] {
        var months = Set<Date>()
        for asset in scoredAssets {
            if let date = asset.creationDate {
                months.insert(Self.startOfMonth(for: date))
            }
        }
        return months.sorted(by: >)
    }

    func groupedByMonth(_ assets: [ScoredAsset]) -> [(monthStart: Date, assets: [ScoredAsset])] {
        var groups: [Date: [ScoredAsset]] = [:]
        for asset in assets {
            let key = asset.creationDate.map { Self.startOfMonth(for: $0) } ?? .distantPast
            groups[key, default: []].append(asset)
        }
        return groups.keys.sorted(by: >).map { key in
            (monthStart: key, assets: groups[key] ?? [])
        }
    }

    func reviewQueue() -> [ScoredAsset] {
        // scoredAssets is already fileSize-descending per the contract sort.
        scoredAssets.filter { $0.bucket != .inUse && !$0.isProtected }
    }

    // MARK: - Usage tracking

    func recordView(of id: String) {
        recordUsage(.view, id: id)
    }

    /// `destination` is the share target when known (from the in-app share sheet's
    /// activityType) — e.g. "WhatsApp", "Instagram".
    func recordShare(of id: String, destination: String? = nil) {
        recordUsage(.share, id: id, destination: destination)
    }

    func recordExport(of id: String) {
        recordUsage(.export, id: id)
    }

    /// Share destinations recorded for an asset, most-used first.
    func shareDestinations(for id: String) -> [(name: String, count: Int)] {
        let target = id
        let descriptor = FetchDescriptor<UsageEvent>(
            predicate: #Predicate { $0.assetLocalIdentifier == target }
        )
        let events = (try? modelContainer.mainContext.fetch(descriptor)) ?? []
        var counts: [String: Int] = [:]
        for event in events where event.eventType == .share {
            if let destination = event.destination {
                counts[destination, default: 0] += 1
            }
        }
        return counts.sorted { $0.value > $1.value }.map { (name: $0.key, count: $0.value) }
    }

    /// Updates the in-memory `ScoredAsset` after logging an event, without a full
    /// rescan. A VIEW or EXPORT only refreshes `lastUsedAt` — since `bucket` is
    /// computed from `lastMeaningfulUseAt`/`lastUsedAt`, that alone is enough to
    /// move a never-tracked asset into Probably Unused without granting
    /// protection. Only a SHARE — the photo actually going to another app like
    /// WhatsApp or Instagram — refreshes `lastMeaningfulUseAt`, which the recency
    /// window promotes to In Use and (when the setting is on) grants the
    /// "recently shared" auto-protection.
    private func recordUsage(_ type: UsageEventType, id: String, destination: String? = nil) {
        UsageEventLogger(context: modelContainer.mainContext).log(type, assetLocalIdentifier: id, destination: destination)

        guard let index = scoredIndexByID[id], scoredAssets.indices.contains(index) else { return }
        let old = scoredAssets[index]
        let now = Date.now
        let isMeaningfulUse = (type == .share)
        let autoProtectRecentlyUsed =
            (UserDefaults.standard.object(forKey: SettingsKeys.autoProtectRecentlyUsed) as? Bool) ?? true

        let newMeaningfulUseAt = isMeaningfulUse ? now : old.lastMeaningfulUseAt
        let isProtected = old.isProtected || (isMeaningfulUse && autoProtectRecentlyUsed)
        let protectionReason: ProtectionReason? = old.isProtected
            ? old.protectionReason
            : (isProtected ? .recentUse : nil)

        scoredAssets[index] = ScoredAsset(
            id: old.id,
            score: isProtected ? 0 : old.score,
            fileSize: old.fileSize,
            creationDate: old.creationDate,
            lastUsedAt: now,
            lastMeaningfulUseAt: newMeaningfulUseAt,
            isProtected: isProtected,
            protectionReason: protectionReason,
            isVideo: old.isVideo,
            isScreenshot: old.isScreenshot,
            isFavorite: old.isFavorite
        )
        recomputeReclaimableBytes()
    }

    // MARK: - Protection

    func protect(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let context = modelContainer.mainContext
        let idsToMatch = ids
        let descriptor = FetchDescriptor<ProtectedAssetRecord>(
            predicate: #Predicate { idsToMatch.contains($0.assetLocalIdentifier) }
        )
        let existing = Set(((try? context.fetch(descriptor)) ?? []).map(\.assetLocalIdentifier))
        let now = Date.now
        for id in ids where !existing.contains(id) {
            context.insert(ProtectedAssetRecord(assetLocalIdentifier: id, reason: .manual, protectedAt: now))
        }
        do {
            try context.save()
        } catch {
            logger.error("Failed to save manual protections: \(error.localizedDescription)")
        }

        manualProtectionIDs.formUnion(ids)
        for id in ids {
            guard let index = scoredIndexByID[id], scoredAssets.indices.contains(index) else { continue }
            let old = scoredAssets[index]
            scoredAssets[index] = ScoredAsset(
                id: old.id, score: 0, fileSize: old.fileSize, creationDate: old.creationDate,
                lastUsedAt: old.lastUsedAt, lastMeaningfulUseAt: old.lastMeaningfulUseAt,
                isProtected: true, protectionReason: .manual,
                isVideo: old.isVideo, isScreenshot: old.isScreenshot, isFavorite: old.isFavorite
            )
        }
        recomputeReclaimableBytes()
    }

    func unprotect(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let context = modelContainer.mainContext
        let idsToMatch = ids
        let descriptor = FetchDescriptor<ProtectedAssetRecord>(
            predicate: #Predicate { idsToMatch.contains($0.assetLocalIdentifier) }
        )
        let records = (try? context.fetch(descriptor)) ?? []
        for record in records where record.reason == .manual {
            context.delete(record)
        }
        do {
            try context.save()
        } catch {
            logger.error("Failed to remove manual protections: \(error.localizedDescription)")
        }

        manualProtectionIDs.subtract(ids)

        // Re-evaluate just the affected assets; lower-precedence protections
        // (favorite / keep album / recent use) may still apply.
        let settings = ScoringEngine.Settings.fromUserDefaults()
        let now = Date.now
        for id in ids {
            guard let index = scoredIndexByID[id],
                  scoredAssets.indices.contains(index),
                  let phAsset = assetsByID[id] else { continue }
            let old = scoredAssets[index]
            let membership = Self.albumMembership(of: phAsset)
            let inputs = ScoringEngine.Inputs(
                isFavorite: phAsset.isFavorite,
                isScreenshot: old.isScreenshot,
                isVideo: old.isVideo,
                creationDate: old.creationDate,
                fileSize: old.fileSize,
                isEdited: cachedIsEdited(for: id),
                isManuallyProtected: false,
                isInKeepAlbum: membership.inKeepAlbum,
                isInAnyUserAlbum: membership.inAnyUserAlbum,
                lastUsedAt: old.lastUsedAt,
                lastMeaningfulUseAt: old.lastMeaningfulUseAt
            )
            scoredAssets[index] = ScoringEngine.evaluate(id: id, inputs: inputs, settings: settings, now: now)
        }
        recomputeReclaimableBytes()
    }

    func isManuallyProtected(_ id: String) -> Bool {
        manualProtectionIDs.contains(id)
    }

    // MARK: - Deletion

    /// Deletes via PhotoKit (system confirmation included) and returns bytes freed.
    func delete(_ ids: [String]) async throws -> Int64 {
        let assets = ids.compactMap { assetsByID[$0] }
        guard !assets.isEmpty else { return 0 }

        try await photoService.deleteAssets(assets)

        let deletedIDs = Set(assets.map(\.localIdentifier))
        var freedBytes: Int64 = 0
        for id in deletedIDs {
            if let scored = scoredAsset(for: id) {
                freedBytes += scored.fileSize
            }
            assetsByID.removeValue(forKey: id)
        }
        scoredAssets.removeAll { deletedIDs.contains($0.id) }
        rebuildIndex()
        manualProtectionIDs.subtract(deletedIDs)
        totalLibraryBytes = max(0, totalLibraryBytes - freedBytes)
        recomputeReclaimableBytes()
        purgeRecords(for: Array(deletedIDs))
        return freedBytes
    }

    // MARK: - Reports & maintenance

    func monthlyReport() -> MonthlyReportData {
        let usageLogger = UsageEventLogger(context: modelContainer.mainContext)
        let calendar = Calendar.current
        let currentMonthStart = Self.startOfMonth(for: .now)

        var stats: [MonthlyReportData.MonthStat] = []
        for offset in -5...0 {
            guard let monthStart = calendar.date(byAdding: .month, value: offset, to: currentMonthStart) else {
                continue
            }
            let usedCount = (try? usageLogger.usedAssetIDs(inMonthOf: monthStart))?.count ?? 0
            let untouchedCount = max(0, totalAssetCount - usedCount)
            stats.append(MonthlyReportData.MonthStat(
                id: Self.monthIDFormatter.string(from: monthStart),
                monthStart: monthStart,
                usedCount: usedCount,
                untouchedCount: untouchedCount
            ))
        }

        let current = stats.last
        return MonthlyReportData(
            currentMonthUsed: current?.usedCount ?? 0,
            currentMonthUntouched: current?.untouchedCount ?? totalAssetCount,
            unusedBytes: reclaimableBytes,
            monthlyStats: stats
        )
    }

    func resetTrackingData() {
        let context = modelContainer.mainContext
        do {
            try context.delete(model: UsageEvent.self)
            try context.delete(model: AssetScoreRecord.self)
            try context.delete(model: AssetHashRecord.self)
            try context.save()
        } catch {
            logger.error("Failed to reset tracking data: \(error.localizedDescription)")
        }
        Task { await rescan() }
    }

    func resetManualProtections() {
        let context = modelContainer.mainContext
        do {
            try context.delete(model: ProtectedAssetRecord.self)
            try context.save()
        } catch {
            logger.error("Failed to reset manual protections: \(error.localizedDescription)")
        }
        manualProtectionIDs.removeAll()
        Task { await rescan() }
    }

    // MARK: - Hash index

    /// Builds the perceptual-hash index for up to `maxAssets` un-hashed image assets
    /// at background priority, then reconciles unmatched share-extension events.
    func buildHashIndex(maxAssets: Int) async {
        guard maxAssets > 0 else { return }
        guard authorizationStatus == .authorized || authorizationStatus == .limited else { return }
        guard !isBuildingHashIndex else { return }
        isBuildingHashIndex = true
        defer { isBuildingHashIndex = false }

        let container = modelContainer
        await Task.detached(priority: .background) {
            await Self.performHashIndexing(container: container, maxAssets: maxAssets)
        }.value
    }

    // MARK: - Background scan (off the main actor)

    private nonisolated static func performScan(
        container: ModelContainer,
        service: PhotoLibraryService,
        settings: ScoringEngine.Settings,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async -> ScanResult {
        // ModelContext is not Sendable — create it here, on the executor that uses it.
        let context = ModelContext(container)

        let fetchResult = service.fetchAllAssets()
        let membership = service.albumMembership()
        let usageLogger = UsageEventLogger(context: context)
        let lastUsage: [String: Date]
        let lastMeaningfulUsage: [String: Date]
        do {
            lastUsage = try usageLogger.lastUsageByAsset()
            lastMeaningfulUsage = try usageLogger.lastMeaningfulUseByAsset()
        } catch {
            logger.error("Failed to load usage history: \(error.localizedDescription)")
            lastUsage = [:]
            lastMeaningfulUsage = [:]
        }

        let protectionRecords = (try? context.fetch(FetchDescriptor<ProtectedAssetRecord>())) ?? []
        let manualIDs = Set(protectionRecords.filter { $0.reason == .manual }.map(\.assetLocalIdentifier))

        var recordsByID: [String: AssetScoreRecord] = [:]
        for record in (try? context.fetch(FetchDescriptor<AssetScoreRecord>())) ?? [] {
            recordsByID[record.assetLocalIdentifier] = record
        }

        let total = fetchResult.count
        var scored: [ScoredAsset] = []
        scored.reserveCapacity(total)
        var assetsByID: [String: PHAsset] = [:]
        assetsByID.reserveCapacity(total)
        var totalBytes: Int64 = 0
        var reclaimableBytes: Int64 = 0
        let now = Date.now
        let chunkSize = 500

        var index = 0
        while index < total {
            let upperBound = min(index + chunkSize, total)
            autoreleasepool {
                for position in index..<upperBound {
                    let asset = fetchResult.object(at: position)
                    let id = asset.localIdentifier
                    assetsByID[id] = asset

                    // Reuse cached resource info when the asset hasn't changed;
                    // otherwise recompute via PHAssetResource (expensive).
                    let fileSize: Int64
                    let isEdited: Bool
                    let record: AssetScoreRecord
                    if let cached = recordsByID[id],
                       cached.computedAt > .distantPast,
                       cached.modificationDate == asset.modificationDate {
                        fileSize = cached.fileSize
                        isEdited = cached.isEdited
                        record = cached
                    } else {
                        let info = service.resourceInfo(for: asset)
                        fileSize = info.fileSize
                        isEdited = info.isEdited
                        if let existing = recordsByID[id] {
                            record = existing
                        } else {
                            let fresh = AssetScoreRecord(assetLocalIdentifier: id)
                            context.insert(fresh)
                            recordsByID[id] = fresh
                            record = fresh
                        }
                        record.fileSize = fileSize
                        record.isEdited = isEdited
                        record.modificationDate = asset.modificationDate
                    }

                    let inputs = ScoringEngine.Inputs(
                        isFavorite: asset.isFavorite,
                        isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                        isVideo: asset.mediaType == .video,
                        creationDate: asset.creationDate,
                        fileSize: fileSize,
                        isEdited: isEdited,
                        isManuallyProtected: manualIDs.contains(id),
                        isInKeepAlbum: membership.inKeepAlbum.contains(id),
                        isInAnyUserAlbum: membership.inAnyUserAlbum.contains(id),
                        lastUsedAt: lastUsage[id],
                        lastMeaningfulUseAt: lastMeaningfulUsage[id]
                    )
                    let scoredAsset = ScoringEngine.evaluate(id: id, inputs: inputs, settings: settings, now: now)

                    record.score = scoredAsset.score
                    record.isScreenshot = inputs.isScreenshot
                    record.isVideo = inputs.isVideo
                    record.creationDate = asset.creationDate
                    record.computedAt = now

                    scored.append(scoredAsset)
                    totalBytes += fileSize
                    if scoredAsset.bucket != .inUse {
                        reclaimableBytes += fileSize
                    }
                }
            }

            do {
                try context.save()
            } catch {
                logger.error("Failed to save score cache chunk: \(error.localizedDescription)")
            }
            index = upperBound
            onProgress(total > 0 ? Double(index) / Double(total) : 1.0)
            await Task.yield()
        }
        if total == 0 {
            onProgress(1.0)
        }

        return ScanResult(
            scoredAssets: ScoringEngine.sortForDisplay(scored),
            assetsByID: assetsByID,
            manualProtectionIDs: manualIDs,
            totalLibraryBytes: totalBytes,
            reclaimableBytes: reclaimableBytes
        )
    }

    // MARK: - Background hash indexing (off the main actor)

    private nonisolated static func performHashIndexing(container: ModelContainer, maxAssets: Int) async {
        let context = ModelContext(container)

        let hashedIDs: Set<String> = {
            let records = (try? context.fetch(FetchDescriptor<AssetHashRecord>())) ?? []
            return Set(records.map(\.assetLocalIdentifier))
        }()

        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let fetchResult = PHAsset.fetchAssets(with: options)

        var pending: [PHAsset] = []
        fetchResult.enumerateObjects { asset, _, stop in
            if !hashedIDs.contains(asset.localIdentifier) {
                pending.append(asset)
                if pending.count >= maxAssets {
                    stop.pointee = true
                }
            }
        }

        let imageManager = PHImageManager.default()
        var processedSinceSave = 0
        for asset in pending {
            if Task.isCancelled { break }
            guard let image = await requestFastThumbnail(for: asset, manager: imageManager) else { continue }
            autoreleasepool {
                if let cgImage = image.cgImage {
                    let hash = PerceptualHash.dHash(for: cgImage)
                    context.insert(AssetHashRecord(assetLocalIdentifier: asset.localIdentifier, dHash: hash))
                }
            }
            processedSinceSave += 1
            if processedSinceSave >= 500 {
                do {
                    try context.save()
                } catch {
                    logger.error("Failed to save hash index chunk: \(error.localizedDescription)")
                }
                processedSinceSave = 0
                await Task.yield()
            }
        }
        do {
            try context.save()
        } catch {
            logger.error("Failed to save hash index: \(error.localizedDescription)")
        }

        reconcileUnmatchedEvents(context: context)
    }

    /// Requests a tiny fast-format thumbnail. PhotoKit may invoke the handler more
    /// than once, so the continuation is guarded against double-resume.
    private nonisolated static func requestFastThumbnail(
        for asset: PHAsset,
        manager: PHImageManager
    ) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        options.isSynchronous = false
        let targetSize = CGSize(width: 64, height: 64)

        return await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            let resumeGuard = OSAllocatedUnfairLock(initialState: false)
            manager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFill,
                options: options
            ) { image, _ in
                let shouldResume = resumeGuard.withLock { alreadyResumed -> Bool in
                    guard !alreadyResumed else { return false }
                    alreadyResumed = true
                    return true
                }
                guard shouldResume else { return }
                continuation.resume(returning: image)
            }
        }
    }

    /// Rewrites "unmatched-dhash:<hex>" share events to real asset identifiers when a
    /// hash-index entry lies within the Hamming-distance match threshold.
    private nonisolated static func reconcileUnmatchedEvents(context: ModelContext) {
        let usageLogger = UsageEventLogger(context: context)
        guard let unmatched = try? usageLogger.unmatchedEvents(), !unmatched.isEmpty else { return }
        let records = (try? context.fetch(FetchDescriptor<AssetHashRecord>())) ?? []
        guard !records.isEmpty else { return }

        var didRewrite = false
        for event in unmatched {
            let hexPart = event.assetLocalIdentifier.dropFirst(AppConfig.unmatchedEventPrefix.count)
            // hash == 0 is the extension's "couldn't hash" sentinel — never match it.
            guard hexPart.count == 16, let hash = UInt64(hexPart, radix: 16), hash != 0 else { continue }

            var bestID: String?
            var bestDistance = PerceptualHash.matchThreshold + 1
            for record in records {
                let distance = PerceptualHash.hammingDistance(hash, record.dHash)
                if distance < bestDistance {
                    bestDistance = distance
                    bestID = record.assetLocalIdentifier
                }
            }
            if let bestID, bestDistance <= PerceptualHash.matchThreshold {
                event.assetLocalIdentifier = bestID
                didRewrite = true
            }
        }
        if didRewrite {
            do {
                try context.save()
            } catch {
                logger.error("Failed to save reconciled share events: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Private helpers

    private func rebuildIndex() {
        var index: [String: Int] = [:]
        index.reserveCapacity(scoredAssets.count)
        for (position, asset) in scoredAssets.enumerated() {
            index[asset.id] = position
        }
        scoredIndexByID = index
    }

    private func recomputeReclaimableBytes() {
        var total: Int64 = 0
        for asset in scoredAssets where asset.bucket != .inUse {
            total += asset.fileSize
        }
        reclaimableBytes = total
    }

    private func cachedIsEdited(for id: String) -> Bool {
        let target = id
        var descriptor = FetchDescriptor<AssetScoreRecord>(
            predicate: #Predicate { $0.assetLocalIdentifier == target }
        )
        descriptor.fetchLimit = 1
        return ((try? modelContainer.mainContext.fetch(descriptor)) ?? []).first?.isEdited ?? false
    }

    private func purgeRecords(for ids: [String]) {
        guard !ids.isEmpty else { return }
        let context = modelContainer.mainContext
        let idsToMatch = ids
        do {
            try context.delete(model: AssetScoreRecord.self,
                               where: #Predicate { idsToMatch.contains($0.assetLocalIdentifier) })
            try context.delete(model: AssetHashRecord.self,
                               where: #Predicate { idsToMatch.contains($0.assetLocalIdentifier) })
            try context.delete(model: ProtectedAssetRecord.self,
                               where: #Predicate { idsToMatch.contains($0.assetLocalIdentifier) })
            try context.save()
        } catch {
            logger.error("Failed to purge records for deleted assets: \(error.localizedDescription)")
        }
    }

    /// Per-asset album membership (cheap, used for spot re-evaluation on unprotect).
    private nonisolated static func albumMembership(of asset: PHAsset) -> (inAnyUserAlbum: Bool, inKeepAlbum: Bool) {
        var inAnyUserAlbum = false
        var inKeepAlbum = false
        let collections = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
        collections.enumerateObjects { collection, _, _ in
            guard collection.assetCollectionSubtype == .albumRegular else { return }
            inAnyUserAlbum = true
            if let title = collection.localizedTitle?.lowercased(),
               AppConfig.protectedAlbumNames.contains(title) {
                inKeepAlbum = true
            }
        }
        return (inAnyUserAlbum, inKeepAlbum)
    }

    private nonisolated static func startOfMonth(for date: Date) -> Date {
        Calendar.current.dateInterval(of: .month, for: date)?.start ?? date
    }

    private static let monthIDFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM"
        return formatter
    }()
}
