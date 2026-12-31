// The iPad's Photos and Files import flow and its optional Photos export.
#if os(iOS) && !targetEnvironment(macCatalyst)
import Photos
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import os

@MainActor
enum PadPresenter {
    static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.filter { $0.activationState == .foregroundActive }.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow),
              var top = window.rootViewController else { return nil }
        while let next = top.presentedViewController {
            guard !next.isBeingDismissed else { return nil }
            top = next
        }
        return top.viewIfLoaded?.window != nil ? top : nil
    }
}

/// The source sheet owns its dismissal. Start the next picker only after UIKit has finished it.
@MainActor
final class PadImportSource: UITableViewController, UIAdaptivePresentationControllerDelegate {
    private enum Choice { case photos, files }
    private var answer: CheckedContinuation<Choice?, Never>?
    private static var choosing = false

    static func pick(multiple: Bool) async -> [URL]? {
        guard !choosing, let presenter = PadPresenter.top() else { return nil }
        choosing = true
        defer { choosing = false }
        let menu = PadImportSource(style: .insetGrouped)
        menu.title = L("Import Photos")
        menu.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: menu, action: #selector(cancel))
        let sheet = UINavigationController(rootViewController: menu)
        sheet.modalPresentationStyle = .formSheet
        sheet.preferredContentSize = CGSize(width: 380, height: 225)
        let choice = await withCheckedContinuation { continuation in
            menu.answer = continuation
            sheet.presentationController?.delegate = menu
            presenter.present(sheet, animated: true)
        }
        switch choice {
        case .photos?: return await PadPhotosPicker.pick(multiple: multiple)
        case .files?: return await PadDocumentPicker.pick(types: [.image, .rawImage, .folder], multiple: multiple)
        case nil: return nil
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 2 }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        content.text = indexPath.row == 0 ? L("Photos") : L("Files or memory card")
        content.image = UIImage(systemName: indexPath.row == 0 ? "photo.on.rectangle" : "folder")
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        finish(indexPath.row == 0 ? .photos : .files)
    }

    @objc private func cancel() { finish(nil) }

    private func finish(_ choice: Choice?) {
        guard let continuation = answer else { return }
        answer = nil
        dismiss(animated: true) { continuation.resume(returning: choice) }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        answer?.resume(returning: nil)
        answer = nil
    }
}

@MainActor
final class PadPhotosPicker: NSObject, PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private var answer: CheckedContinuation<[PHPickerResult], Never>?

    static func pick(multiple: Bool, transfer: PadDirectImport? = nil, onProgress: (@MainActor (Int, Int) -> Void)? = nil) async -> [URL]? {
        guard let presenter = PadPresenter.top() else { return nil }
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selectionLimit = multiple ? 0 : 1
        configuration.selection = .ordered
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        let delegate = PadPhotosPicker()
        picker.delegate = delegate
        let results = await withCheckedContinuation { continuation in
            delegate.answer = continuation
            picker.presentationController?.delegate = delegate
            presenter.present(picker, animated: true)
        }
        withExtendedLifetime(delegate) {}
        guard !results.isEmpty else { return nil }

        // The picker has already dismissed. Keep file I/O inside the provider's callback, while the
        // provider's temporary URL is valid. Holding only one incoming file at a time suits large RAWs.
        let token = PadActivity.shared.begin()
        defer { PadActivity.shared.end(token) }
        var files: [URL] = []
        do {
            transfer?.picked = results.count
            let folder = try PadPhotosImport.freshFolder()
            if let transfer {
                files = try await transfer.prepare(count:results.count,in:folder) { index in
                    try await PadPhotosImport.copyOriginal(of:results[index],into:folder,transfer:transfer)
                } progress: { onProgress?($0,$1) }
            } else {
                onProgress?(0,results.count)
                for (index,result) in results.enumerated() {
                    if let file = try? await PadPhotosImport.copyOriginal(of:result,into:folder) { files.append(file) }
                    onProgress?(index+1,results.count)
                }
            }
            if files.isEmpty { PadPhotosImport.discardGroup(folder) }
        } catch {
            if let transfer { transfer.firstError = error.localizedDescription; return nil }
            await report(L("Could not prepare the import folder.") + "\n" + error.localizedDescription)
            return nil
        }
        if transfer == nil, files.count < results.count {
            let unread = results.count - files.count
            Log.warn(.library, "pad photos: files not read", ["picked": results.count, "unread": unread])
            await report(L("Read \(files.count) of \(results.count) selected photos. Download the remaining originals in Photos or import them from Files."))
        }
        return files.isEmpty ? nil : files
    }

    private static func report(_ message: String) async {
        guard let presenter = PadPresenter.top() else { return }
        await withCheckedContinuation { (answer: CheckedContinuation<Void, Never>) in
            let alert = UIAlertController(title: L("Import Photos"), message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L("OK"), style: .default) { _ in answer.resume() })
            presenter.present(alert, animated: true)
        }
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        guard let continuation = answer else { return }
        answer = nil
        picker.dismiss(animated: true) { continuation.resume(returning: results) }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        answer?.resume(returning: [])
        answer = nil
    }
}

enum PadPhotosImport {
    private static let root = FileManager.default.temporaryDirectory.appendingPathComponent("PhotosImport", isDirectory: true)

    private static func realDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink == false
    }

    private static func ownedGroup(_ group: URL) -> Bool {
        UUID(uuidString:group.lastPathComponent) != nil &&
            group.deletingLastPathComponent().resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path &&
            realDirectory(root) && realDirectory(group)
    }

    static func isStaged(_ url: URL) -> Bool {
        ownedGroup(url.standardizedFileURL.deletingLastPathComponent())
    }

    static func discardGroup(_ group: URL) {
        guard ownedGroup(group) else { return }
        try? FileManager.default.removeItem(at:group)
    }

    static func discard(_ urls: [URL]) {
        let fm = FileManager.default
        for url in urls where isStaged(url) {
            try? fm.removeItem(at:url)
            let group = url.deletingLastPathComponent()
            if (try? fm.contentsOfDirectory(atPath:group.path))?.isEmpty == true { discardGroup(group) }
        }
    }

    // Static initialization serializes first use across all windows. No group in
    // this process can exist until this has finished, even if a picker wins startup.
    private static let sweep: Void = {
        guard realDirectory(root) else { return }
        for group in (try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? [] {
            discardGroup(group)
        }
    }()
    static func cleanPreviousLaunch() { _ = sweep }

    static func freshFolder() throws -> URL {
        cleanPreviousLaunch()
        let fm = FileManager.default
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        guard realDirectory(root) else { throw CocoaError(.fileWriteUnknown) }
        let folder = root.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        return folder
    }

    /// Photos can offer a rendered image for a RAW + JPEG pair. When the selected asset is
    /// already readable, its RAW resource is the original even if the picker only offers JPEG.
    @MainActor static func copyOriginal(of result: PHPickerResult, into folder: URL, transfer: PadDirectImport? = nil) async throws -> URL? {
        let provider = result.itemProvider
        let types = provider.registeredContentTypes
        let rawType = types.first { $0.conforms(to: .rawImage) }
        if let rawType, let url = try await copy(provider, as:rawType, into:folder, transfer:transfer) { return url }

        guard transfer?.stopping != true, !Task.isCancelled else { return nil }
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if access == .authorized || access == .limited, let id = result.assetIdentifier,
           let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
           let raw = PHAssetResource.assetResources(for: asset).first(where: {
               ($0.type == .photo || $0.type == .alternatePhoto)
                   && UTType($0.uniformTypeIdentifier)?.conforms(to: .rawImage) == true
           }) {
            let leaf = raw.originalFilename
            let url = destination(for: URL(fileURLWithPath: leaf), suggestedName: leaf,
                                  type: UTType(raw.uniformTypeIdentifier) ?? .rawImage, in: folder)
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            do {
                try await stream(raw,options:options,to:url,transfer:transfer)
                return url
            } catch {
                try? FileManager.default.removeItem(at: url)
                if error is PadDirectImport.Issue { throw error }
                return nil
            }
        }
        guard rawType == nil, let image = types.first(where: { $0.conforms(to: .image) }) else { return nil }
        return try await copy(provider, as:image, into:folder, transfer:transfer)
    }

    // PhotoKit streams RAW data on a serial queue, including iCloud originals
    // whose sizes are unknown up front. Wait for completion before deleting files.
    @MainActor private static func stream(_ raw: PHAssetResource, options: PHAssetResourceRequestOptions,
                                          to url: URL, transfer: PadDirectImport?) async throws {
        try Data().write(to:url,options:.withoutOverwriting)
        let handle = try FileHandle(forWritingTo:url)
        defer { transfer?.cancelPreparation = nil; try? handle.close() }
        let failure = OSAllocatedUnfairLock<Error?>(initialState:nil)
        let manager = PHAssetResourceManager.default()
        let direct = transfer != nil
        try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Void,Error>) in
            let id = manager.requestData(for:raw,options:options) { data in
                guard failure.withLock({ $0 == nil }) else { return }
                do {
                    if direct { try PadDirectImport.check(url,bytes:Int64(data.count)) }
                    try handle.write(contentsOf:data)
                } catch { failure.withLock { $0 = error } }
            } completionHandler: { error in
                if let issue = failure.withLock({ $0 }) ?? error { reply.resume(throwing:issue) }
                else { reply.resume() }
            }
            transfer?.cancelPreparation = { manager.cancelDataRequest(id) }
        }
    }

    @MainActor private static func copy(_ provider: NSItemProvider, as type: UTType, into folder: URL,
                                        transfer: PadDirectImport?) async throws -> URL? {
        let name = provider.suggestedName
        let direct = transfer != nil
        defer { transfer?.cancelPreparation = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let progress = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, _ in
                guard let url else { continuation.resume(returning:nil); return }
                let destination = destination(for:url,suggestedName:name,type:type,in:folder)
                do {
                    if direct, let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize {
                        try PadDirectImport.check(folder,bytes:Int64(size))
                    }
                    try FileManager.default.copyItem(at:url,to:destination)
                    continuation.resume(returning:destination)
                } catch {
                    if error is PadDirectImport.Issue { continuation.resume(throwing:error) }
                    else { continuation.resume(returning:nil) }
                }
            }
            transfer?.cancelPreparation = { progress.cancel() }
        }
    }

    static func destination(for source: URL, suggestedName: String?, type: UTType, in folder: URL) -> URL {
        let type = PadPhotoImportType.resolve(type, from: source)
        let leaf = ((suggestedName ?? "") as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let proposed = leaf as NSString
        let sourceExt = source.pathExtension
        let ext = [sourceExt, proposed.pathExtension].first { ext in
            guard !ext.isEmpty, let actual = UTType(filenameExtension: ext) else { return false }
            return actual.conforms(to: type) || (type.conforms(to: .rawImage) && actual.conforms(to: .rawImage))
        } ?? type.preferredFilenameExtension ?? (sourceExt.isEmpty ? "img" : sourceExt)
        let hasExtension = proposed.pathExtension.caseInsensitiveCompare(ext) == .orderedSame
            || (UTType(filenameExtension: proposed.pathExtension)?.conforms(to: .image) == true)
        let candidate = hasExtension ? proposed.deletingPathExtension : leaf
        let usable = !candidate.isEmpty && !candidate.hasPrefix(".") && !candidate.contains("/")
        let fallback = source.deletingPathExtension().lastPathComponent
        let stem = usable ? candidate : (fallback.isEmpty || fallback.hasPrefix(".") ? "Photo" : fallback)
        var destination = folder.appendingPathComponent(stem).appendingPathExtension(ext)
        var suffix = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent("\(stem)-\(suffix)").appendingPathExtension(ext)
            suffix += 1
        }
        return destination
    }
}

enum PadPhotoLibrary {
    /// The app is Still ｜ 定格 since 2026-12; exports made before stay in the old "SpektraLab" album.
    static let album = "Still"
    static let exportKey = "pad.export.toPhotos"
    static var exportsToPhotos: Bool { UserDefaults.standard.object(forKey: exportKey) as? Bool ?? true }

    enum Outcome: Sendable, Equatable {
        case saved, savedWithoutAlbum, denied
        case failed(String)
    }

    /// Saving from the editor needs only add permission. Existing full access also permits filing in the album.
    enum AddAccess { case album, library }
    static func requestAddAccess() async -> AddAccess? {
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized { return .album }
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        return status == .authorized || status == .limited ? .library : nil
    }

    static func save(_ file: URL, named name: String, receipt: URL? = nil) async -> Outcome {
        let read = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        var add = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        let canUseAlbum: Bool
        if read == .authorized {
            canUseAlbum = true
        } else if read == .limited || add == .authorized {
            canUseAlbum = false
        } else if read == .notDetermined && add == .notDetermined {
            // First export asks once. An existing add-only grant never triggers a broader request.
            let choice = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            canUseAlbum = choice == .authorized
            add = PHPhotoLibrary.authorizationStatus(for: .addOnly)
            guard canUseAlbum || choice == .limited || add == .authorized else { return .denied }
        } else {
            if add == .notDetermined { add = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
            guard add == .authorized else { return .denied }
            canUseAlbum = false
        }
        return await save(file, named: name, access: canUseAlbum ? .album : .library, receipt: receipt)
    }

    static func save(_ file: URL, named name: String, access: AddAccess, receipt: URL? = nil) async -> Outcome {
        let canUseAlbum = access == .album
        let existingID = canUseAlbum ? findAlbumID() : nil
        let filed = OSAllocatedUnfairLock(initialState: false)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let asset = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = name
                asset.addResource(with: .photo, fileURL: file, options: options)
                guard let photo = asset.placeholderForCreatedAsset else { return }
                if let receipt { try? Data(photo.localIdentifier.utf8).write(to:receipt,options:.atomic) }
                guard canUseAlbum else { return }
                let change: PHAssetCollectionChangeRequest?
                if let existingID {
                    let collection = PHAssetCollection.fetchAssetCollections(
                        withLocalIdentifiers: [existingID], options: nil).firstObject
                    change = collection.flatMap { PHAssetCollectionChangeRequest(for: $0) }
                } else {
                    change = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: album)
                }
                if let change {
                    change.addAssets([photo] as NSArray)
                    filed.withLock { $0 = true }
                }
            }
            return filed.withLock { $0 } ? .saved : .savedWithoutAlbum
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private static func findAlbumID() -> String? {
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        return (0..<albums.count).lazy.map { albums.object(at: $0) }
            .first { $0.localizedTitle == album }?.localIdentifier
    }
}
#endif
