//  StartingPictures.swift — Compare's 之前 for a RAW: Apple's decode of the file with nothing done (`StartingPoint.swift`).
//
//  A RAW's "original" was its camera's embedded JPEG (`ThumbnailStore`), which is another developer's picture: the
//  owner's NEF, No Film and nothing done, showed two different halves in Compare (2026-12-11). This holds, for the few
//  frames last opened, the picture the film-off develop of the frame's starting point makes — the same decode, the same
//  output transform, at the page's preview size — and `FrameView` shows it wherever *Original* is asked for. Until it
//  has landed, and for anything that is not a single RAW (a JPEG or HEIC is its own original; a pair and a double have
//  theirs), the original is what it was.
//
//  - Made once a frame, in a job of its own that the engine never opens (`EngineRouter.prepareStart`), shortly after
//    the page opens and at once when Compare or Original is asked (`DevelopCanvas`).
//  - Keyed by the file, Apple's decoder (it changes with the system) and the frame's lens correction: the only parts
//    of an edit the starting point keeps that change its pixels. A key that no longer matches shows the camera's
//    picture until the new one lands.
//  - The last `kept` frames only; one let go gives its picture back (`RenderedPictures`).

import Observation
import UIKit

@MainActor
@Observable
final class StartingPictures {
    static let shared = StartingPictures()
    /// Frames whose picture is held.
    static let kept = 6

    private var made: [LibraryFrame.ID: (key: String, picture: PictureRef)] = [:]
    @ObservationIgnored private var order: [LibraryFrame.ID] = []
    @ObservationIgnored private var asking: [LibraryFrame.ID: String] = [:]

    /// Whether a frame's original is its starting point's picture: a single photograph from a RAW.
    static func applies(to frame: LibraryFrame) -> Bool { !frame.isComposite && frame.developsFromRAW }

    /// What the starting point's picture of `frame` under `edit` is made of, as a word.
    static func key(_ frame: LibraryFrame, edit: FrameEdit) -> String {
        let decode = edit.startingPoint().decode
        return [frame.id.uuidString, frame.developSource?.path ?? "", frame.stampOrigin ?? "", DigitalDecode.word,
                decode.pixelsKey + decode.lensRestWord].joined(separator: "|")
    }

    /// The backing images have been released by MemoryRelease. Jobs still in flight
    /// can publish their result when the scheduler admits them again.
    func didReleaseImages() {
        made.removeAll()
        order.removeAll()
    }

    /// The starting point's picture of `frame` as the library has it, or nil (the original as before).
    func picture(of frame: LibraryFrame) -> PictureRef? {
        guard Self.applies(to: frame), let m = made[frame.id], m.key == Self.key(frame, edit: frame.edit) else { return nil }
        return m.picture
    }

    /// Have the picture of `frame` under `edit` made, unless it is here or on its way.
    func want(_ frame: LibraryFrame, edit: FrameEdit, make: @escaping @MainActor () async -> CGImage?) {
        guard Self.applies(to: frame) else { return }
        let key = Self.key(frame, edit: edit)
        guard made[frame.id]?.key != key, asking[frame.id] != key else { return }
        asking[frame.id] = key
        let id = frame.id
        Task { @MainActor [weak self] in
            let image = await make()
            guard let self, self.asking[id] == key else { return }
            self.asking[id] = nil
            guard let image else { return }
            self.keep(id, key: key, picture: RenderedPictures.shared.put(UIImage(cgImage: image)))
        }
    }

    private func keep(_ id: LibraryFrame.ID, key: String, picture: PictureRef) {
        if let old = made[id] { RenderedPictures.shared.remove(old.picture) }
        made[id] = (key, picture)
        order.removeAll { $0 == id }
        order.append(id)
        while order.count > Self.kept {
            let gone = order.removeFirst()
            if let g = made.removeValue(forKey: gone) { RenderedPictures.shared.remove(g.picture) }
        }
    }
}
