import Photos

/// Deletes originals from the Photos library after they were imported into the vault.
/// iOS always shows its own confirmation ("Allow Vaultify to delete N photos?"); deleted items go to
/// "Recently Deleted" in Photos for 30 days — that is an iOS rule apps can't change.
enum PhotoLibraryCleaner {
    enum Outcome {
        case deleted(count: Int, requested: Int)
        /// The user tapped "Don't Allow" in the iOS dialog.
        case declined
        /// No (or only limited and not matching) access to the library.
        case noAccess
        case failed
    }

    static func delete(identifiers: [String]) async -> Outcome {
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard status == .authorized || status == .limited else { return .noAccess }

        let assets = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        // With limited access only photos the user shared with Vaultify can be found (and deleted).
        guard assets.count > 0 else { return .noAccess }
        let found = assets.count
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
            return .deleted(count: found, requested: identifiers.count)
        } catch {
            let code = (error as NSError).code
            // PHPhotosError.userCancelled (3072) — the user kept the originals.
            if code == PHPhotosError.Code.userCancelled.rawValue { return .declined }
            return .failed
        }
    }
}
