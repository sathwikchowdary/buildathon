//  PhotoLibraryService.swift
//  Thin, UI-free PhotoKit wrapper: authorization, fetching, album membership,
//  resource metadata, and deletion. Safe to call from any executor.

import Photos
import UIKit

final class PhotoLibraryService: Sendable {

    init() {}

    // MARK: Authorization

    static func currentAuthorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    // MARK: Fetching

    /// All non-hidden image + video assets, creationDate descending.
    func fetchAllAssets() -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(
            format: "mediaType == %d OR mediaType == %d",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaType.video.rawValue
        )
        return PHAsset.fetchAssets(with: options)
    }

    /// localIdentifiers of assets in ANY user-created album, and separately those in
    /// albums whose lowercased title is one of `AppConfig.protectedAlbumNames`.
    func albumMembership() -> (inAnyUserAlbum: Set<String>, inKeepAlbum: Set<String>) {
        var inAnyUserAlbum = Set<String>()
        var inKeepAlbum = Set<String>()

        let albums = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .albumRegular,
            options: nil
        )
        albums.enumerateObjects { collection, _, _ in
            let isKeepAlbum: Bool
            if let title = collection.localizedTitle?.lowercased() {
                isKeepAlbum = AppConfig.protectedAlbumNames.contains(title)
            } else {
                isKeepAlbum = false
            }

            let members = PHAsset.fetchAssets(in: collection, options: nil)
            members.enumerateObjects { asset, _, _ in
                inAnyUserAlbum.insert(asset.localIdentifier)
                if isKeepAlbum {
                    inKeepAlbum.insert(asset.localIdentifier)
                }
            }
        }
        return (inAnyUserAlbum, inKeepAlbum)
    }

    // MARK: Resource metadata

    /// (total file size, whether the asset was ever edited), derived from
    /// `PHAssetResource`. Expensive — call off the main actor. Size falls back to 0
    /// when PhotoKit does not report it.
    func resourceInfo(for asset: PHAsset) -> (fileSize: Int64, isEdited: Bool) {
        let resources = PHAssetResource.assetResources(for: asset)
        var totalSize: Int64 = 0
        var isEdited = false

        for resource in resources {
            // "fileSize" is not formal API but is the long-standing, standard way to
            // read on-disk size without downloading the original. Guarded cast: 0 on failure.
            if let size = resource.value(forKey: "fileSize") as? Int64 {
                totalSize += size
            }
            switch resource.type {
            case .adjustmentData, .fullSizePhoto, .fullSizeVideo:
                isEdited = true
            default:
                break
            }
        }
        return (totalSize, isEdited)
    }

    // MARK: Deletion

    /// Deletes the given assets (system confirmation sheet is shown by PhotoKit;
    /// assets move to Recently Deleted for 30 days). Throws on failure or user cancel.
    func deleteAssets(_ assets: [PHAsset]) async throws {
        guard !assets.isEmpty else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }
    }
}
