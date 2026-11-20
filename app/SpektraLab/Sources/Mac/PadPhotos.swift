//  PadPhotos.swift — the iPad build's way to and from the Photos library (a personal build for an iPad
//  mini 7). Nothing here is in the Mac Catalyst build.
//
//  - **Import from Photos**: Import asks first, Photos or Files (`PadImportSource`). Photos is the
//    system's own picker (`PHPickerViewController`), which needs no access to the library: it hands over
//    only what is picked. Each picture's **original** is copied out (`preferredAssetRepresentationMode
//    = .current`, the RAW of a RAW + JPEG pair before its JPEG), and the copies go into Import as Files'
//    picks do. Import copies them into the catalog (`MacImportSession.defaultPlacement` on the iPad).
//  - **Export to Photos**: Save to Files' switch, on by default (`PadPhotoLibrary.exportKey`). Every file
//    put in the folder is saved to Photos as well, into an album named SpektraLab where the library is
//    fully open to the app, and among the library's pictures where only adding is allowed.

#if !targetEnvironment(macCatalyst)
import Photos
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// The front-most controller of the key window: what a picker or a question is presented over.
@MainActor
enum PadPresenter {
    static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

// MARK: - Import

/// Where Import's pictures come from on the iPad.
@MainActor
enum PadImportSource {
    enum Choice { case photos, files }

    /// Photos, Files, or nil for Cancel.
    static func ask() async -> Choice? {
        guard let presenter = PadPresenter.top() else { return .files }
        return await withCheckedContinuation { (answer: CheckedContinuation<Choice?, Never>) in
            let alert = UIAlertController(title: "导入照片", message: "从哪里选？", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "相册", style: .default) { _ in answer.resume(returning: .photos) })
            alert.addAction(UIAlertAction(title: "文件", style: .default) { _ in answer.resume(returning: .files) })
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in answer.resume(returning: nil) })
            presenter.present(alert, animated: true)
        }
    }
}

/// The system's photo picker, its picks' originals copied out as files.
@MainActor
final class PadPhotosPicker: NSObject, PHPickerViewControllerDelegate {
    /// The picker on screen keeps its delegate alive: UIKit holds it weakly.
    private static var showing: PadPhotosPicker?
    private var answer: CheckedContinuation<[PHPickerResult], Never>?

    /// The originals of the pictures picked, as files in a folder of their own; nil for Cancel or where
    /// none of them could be read.
    static func pick(multiple: Bool) async -> [URL]? {
        guard showing == nil, let presenter = PadPresenter.top() else { return nil }
        // No `photoLibrary:` — so no access to the library is asked for. The picker shows it; the app
        // sees only what is picked.
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = multiple ? 0 : 1
        configuration.selection = .ordered
        // The picture as it is kept: a RAW stays a RAW, a HEIF is not made a JPEG.
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        let me = PadPhotosPicker()
        picker.delegate = me
        showing = me
        let results = await withCheckedContinuation { (c: CheckedContinuation<[PHPickerResult], Never>) in
            me.answer = c
            presenter.present(picker, animated: true)
        }
        guard !results.isEmpty else { return nil }
        let folder = PadPhotosImport.freshFolder()
        var files: [URL] = []
        var unread = 0
        for result in results {
            if let file = await PadPhotosImport.copyOriginal(of: result.itemProvider, into: folder) { files.append(file) }
            else { unread += 1 }
        }
        if unread > 0 { Log.warn(.library, "pad photos: originals not read", ["picked": results.count, "unread": unread]) }
        return files.isEmpty ? nil : files
    }

    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        MainActor.assumeIsolated {
            picker.dismiss(animated: true)
            answer?.resume(returning: results)   // Cancel is an empty list
            answer = nil
            Self.showing = nil
        }
    }
}

/// The copies a Photos pick makes, under the app's temporary folder.
enum PadPhotosImport {
    static var root: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("PhotosImport", isDirectory: true)
    }

    /// A folder for this pick. Earlier picks' folders a day old or more go: their imports copied them into a
    /// catalog long since. A newer one may still be read by an import under way, and is left.
    static func freshFolder() -> URL {
        let fm = FileManager.default
        let dayAgo = Date().addingTimeInterval(-86_400)
        for old in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            let made = (try? old.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            if made < dayAgo { try? fm.removeItem(at: old) }
        }
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// The original of one picked picture, copied into `folder` under its own name: the RAW where the
    /// picture has one, else the image as kept.
    static func copyOriginal(of provider: NSItemProvider, into folder: URL) async -> URL? {
        let types = provider.registeredContentTypes
        guard let type = types.first(where: { $0.conforms(to: .rawImage) })
                ?? types.first(where: { $0.conforms(to: .image) }) else { return nil }
        let base = provider.suggestedName
        return await withCheckedContinuation { (done: CheckedContinuation<URL?, Never>) in
            // The file handed over is gone when this returns: it is copied before.
            _ = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, _ in
                guard let url else { done.resume(returning: nil); return }
                let fm = FileManager.default
                let stem = (base?.isEmpty == false ? base! : url.deletingPathExtension().lastPathComponent)
                let ext = url.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "img") : url.pathExtension
                var target = folder.appendingPathComponent(stem).appendingPathExtension(ext)
                var n = 2
                while fm.fileExists(atPath: target.path) {
                    target = folder.appendingPathComponent("\(stem)-\(n)").appendingPathExtension(ext)
                    n += 1
                }
                do {
                    try fm.copyItem(at: url, to: target)
                    done.resume(returning: target)
                } catch {
                    done.resume(returning: nil)
                }
            }
        }
    }
}

// MARK: - Export

/// Saving an exported file to the Photos library.
enum PadPhotoLibrary {
    /// The album the exports go into.
    static let album = "SpektraLab"
    /// Save to Files' "Also save to Photos" switch (`MacExportPage`). On unless turned off.
    static let exportKey = "pad.export.toPhotos"

    static var exportsToPhotos: Bool { UserDefaults.standard.object(forKey: exportKey) as? Bool ?? true }

    enum Outcome: Sendable, Equatable {
        /// In the library, in the SpektraLab album.
        case saved
        /// In the library; no album, as only adding is allowed.
        case savedWithoutAlbum
        /// No access to the library at all.
        case denied
        case failed(String)
    }

    /// `file` into the Photos library: into the SpektraLab album (made the first time) where the app may
    /// read the library, among its pictures where it may only add to it.
    static func save(_ file: URL) async -> Outcome {
        var status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        var albumFound: PHAssetCollection?
        var makeAlbum = false
        if status == .authorized {
            albumFound = findAlbum()
            makeAlbum = albumFound == nil
        } else if status != .limited {
            // Full access refused: adding alone is its own, smaller ask.
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else { return .denied }
        }
        let title = album
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, fileURL: file, options: nil)
                guard let placeholder = request.placeholderForCreatedAsset else { return }
                if let albumFound {
                    PHAssetCollectionChangeRequest(for: albumFound)?.addAssets([placeholder] as NSArray)
                } else if makeAlbum {
                    PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                        .addAssets([placeholder] as NSArray)
                }
            }
            return albumFound != nil || makeAlbum ? .saved : .savedWithoutAlbum
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// The SpektraLab album, by its title (PhotoKit fetches no album by title: they are walked).
    private static func findAlbum() -> PHAssetCollection? {
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var found: PHAssetCollection?
        albums.enumerateObjects { collection, _, stop in
            if collection.localizedTitle == album {
                found = collection
                stop.pointee = true
            }
        }
        return found
    }
}
#endif
