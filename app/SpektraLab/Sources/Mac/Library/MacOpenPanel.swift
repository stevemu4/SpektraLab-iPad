// A native picker for pictures, folders and library documents. UIKit's image-only fileImporter
// greys out Capture One packages; unregistered .spkcatalog directories must also remain selectable.
import UIKit
import ObjectiveC
import UniformTypeIdentifiers

@MainActor
enum MacOpenPanel {
    #if DEBUG
    /// A check's answer instead of the panel, for Import's sources (`MacLibraryBrowser.askImport`): the panel
    /// is AppKit's, served from outside the process, and a check in the background cannot press it. `nil`
    /// (none set) shows the real panel; `.some(nil)` is Cancel; `.some(urls)` is those picked. Taken once.
    static var debugAnswer: [URL]??
    /// The answer comes after this long, as a person's would.
    static var debugAnswerAfter: Duration = .zero
    #endif

    /// Folders, pictures and library documents for Import, several (`MacLibraryBrowser.askImport`).
    static func chooseSources() async -> [URL]? {
        #if DEBUG
        if let answer = debugAnswer {
            debugAnswer = nil
            try? await Task.sleep(for: debugAnswerAfter)
            return answer
        }
        #endif
        return await choose(multiple: true)
    }

    static func choose(multiple: Bool) async -> [URL]? {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        // The iPad: Photos (the system's picker, the originals copied out: PadPhotos.swift) or Files'
        // picker, pictures (RAW too) and folders.
        return await PadImportSource.pick(multiple: multiple)
        #else
        guard let cls = NSClassFromString("NSOpenPanel") as? NSObject.Type,
              let panel = cls.perform(NSSelectorFromString("openPanel"))?.takeUnretainedValue() as? NSObject else { return nil }
        panel.setValue(true, forKey: "canChooseFiles")
        panel.setValue(true, forKey: "canChooseDirectories")
        panel.setValue(multiple, forKey: "allowsMultipleSelection")
        panel.setValue(false, forKey: "treatsFilePackagesAsDirectories")
        panel.setValue(L("Open"), forKey: "prompt")
        // No content-type filter: source classification owns acceptance. This also works before the
        // system has registered SpektraLab's document types, instead of silently greying a library out.
        return await withCheckedContinuation { (continuation: CheckedContinuation<[URL]?, Never>) in
            typealias Handler = @convention(block) (Int) -> Void
            let handler: Handler = { response in
                continuation.resume(returning: response == 1 ? panel.value(forKey: "URLs") as? [URL] : nil)
            }
            let sheet = NSSelectorFromString("beginSheetModalForWindow:completionHandler:")
            if let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.keyWindow,
               let native = MacDisplay.nsWindow(for: window), panel.responds(to: sheet) {
                typealias Begin = @convention(c) (NSObject, Selector, NSObject, @escaping Handler) -> Void
                unsafeBitCast(panel.method(for: sheet), to: Begin.self)(panel, sheet, native, handler)
            } else {
                let begin = NSSelectorFromString("beginWithCompletionHandler:")
                typealias Begin = @convention(c) (NSObject, Selector, @escaping Handler) -> Void
                unsafeBitCast(panel.method(for: begin), to: Begin.self)(panel, begin, handler)
            }
        }
        #endif
    }

    static func chooseLibrary() async -> URL? {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let session = UTType(filenameExtension: "spksession") ?? .data
        return await PadDocumentPicker.pick(types: [.folder, .package, session], multiple: false)?.first
        #else
        return await choose(multiple: false)?.first
        #endif
    }

    /// One Adobe lens profile (`.lcp`) for 镜头校正's Add .lcp File… and Settings' Add .lcp…: files only, filtered to
    /// the extension (Adobe registers no type for it, so it is matched by name).
    static func chooseLensProfile() async -> URL? {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let padLCP = UTType(filenameExtension: "lcp") ?? .xml
        return await PadDocumentPicker.pick(types: [padLCP, .xml], multiple: false)?.first
        #else
        guard let cls = NSClassFromString("NSOpenPanel") as? NSObject.Type,
              let panel = cls.perform(NSSelectorFromString("openPanel"))?.takeUnretainedValue() as? NSObject else { return nil }
        panel.setValue(true, forKey: "canChooseFiles")
        panel.setValue(false, forKey: "canChooseDirectories")
        panel.setValue(false, forKey: "allowsMultipleSelection")
        panel.setValue(L("Add"), forKey: "prompt")
        let lcp = UTType(filenameExtension: "lcp") ?? UTType(exportedAs: "com.adobe.lens-profile", conformingTo: .xml)
        panel.setValue([lcp], forKey: "allowedContentTypes")
        return await present(panel)?.first
        #endif
    }

    /// PNG files for Settings › Watermarks' Add…: files only, several at once, filtered to PNG. The filter is the panel's
    /// courtesy; the library checks every file by its content (`WatermarkStore.validate`).
    static func choosePNGs() async -> [URL]? {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        return await PadDocumentPicker.pick(types: [.png], multiple: true)
        #else
        guard let cls = NSClassFromString("NSOpenPanel") as? NSObject.Type,
              let panel = cls.perform(NSSelectorFromString("openPanel"))?.takeUnretainedValue() as? NSObject else { return nil }
        panel.setValue(true, forKey: "canChooseFiles")
        panel.setValue(false, forKey: "canChooseDirectories")
        panel.setValue(true, forKey: "allowsMultipleSelection")
        panel.setValue(L("Add"), forKey: "prompt")
        panel.setValue([UTType.png], forKey: "allowedContentTypes")
        return await present(panel)
        #endif
    }

    private static func present(_ panel: NSObject) async -> [URL]? {
        await withCheckedContinuation { (continuation: CheckedContinuation<[URL]?, Never>) in
            typealias Handler = @convention(block) (Int) -> Void
            let handler: Handler = { response in
                continuation.resume(returning: response == 1 ? panel.value(forKey: "URLs") as? [URL] : nil)
            }
            let sheet = NSSelectorFromString("beginSheetModalForWindow:completionHandler:")
            if let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.keyWindow,
               let native = MacDisplay.nsWindow(for: window), panel.responds(to: sheet) {
                typealias Begin = @convention(c) (NSObject, Selector, NSObject, @escaping Handler) -> Void
                unsafeBitCast(panel.method(for: sheet), to: Begin.self)(panel, sheet, native, handler)
            } else {
                let begin = NSSelectorFromString("beginWithCompletionHandler:")
                typealias Begin = @convention(c) (NSObject, Selector, @escaping Handler) -> Void
                unsafeBitCast(panel.method(for: begin), to: Begin.self)(panel, begin, handler)
            }
        }
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
/// **The iPad's open panel**: UIKit's document picker over the key window, its answer as the Mac panel's —
/// the URLs picked, or nil for Cancel. The URLs are security-scoped, and every caller already brackets its
/// reads with `startAccessingSecurityScopedResource` (the Mac's sandboxed ways in need the same).
@MainActor
final class PadDocumentPicker: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    /// The picker on screen keeps its delegate alive: UIKit holds it weakly.
    private static var showing: PadDocumentPicker?
    private var answer: CheckedContinuation<[URL]?, Never>?

    static func pick(types: [UTType], multiple: Bool) async -> [URL]? {
        guard showing == nil, let presenter = PadPresenter.top() else { return nil }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.allowsMultipleSelection = multiple
        picker.shouldShowFileExtensions = true
        let me = PadDocumentPicker()
        picker.delegate = me
        picker.presentationController?.delegate = me
        showing = me
        return await withCheckedContinuation { (c: CheckedContinuation<[URL]?, Never>) in
            me.answer = c
            presenter.present(picker, animated: true)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finish(urls.isEmpty ? nil : urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finish(nil)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(nil)
    }

    private func finish(_ urls: [URL]?) {
        guard let continuation = answer else { return }
        answer = nil
        Self.showing = nil
        continuation.resume(returning: urls)
    }
}
#endif
