//  StartingPoint.swift — 原图: the frame as Still starts from it (the owner, 2026-12-11).
//
//  Two things the owner asked for that are one idea:
//
//  - **Compare's 之前 is Still's own starting point**, not the camera's. With No Film and nothing done, Compare showed
//    two different pictures: the left half was the camera's own JPEG embedded in the RAW (its picture style, its
//    D-Lighting, its sharpening), the right half Apple's decode of the same RAW (`DigitalDecode`). Now the left half of
//    a RAW is Apple's decode of the file with nothing done (`StartingPictures`), so what Compare shows is only what the
//    film and the edits did.
//  - **还原为原图 (Revert to Original)** sets the frame to exactly that: one step of Undo, after which Compare's two
//    halves are the same picture.
//
//  The starting point is a new frame's edit (`FrameEdit.default`) with the film off. What is the frame's own and not an
//  edit is kept: its RAW decoder, its exposure facts, its grain seed and its camera's seed for a film edge, its lens
//  correction (the frame's own control, as the white balance's reset keeps it), and the film and paper it last wore, so
//  turning the film back on brings them back.

import Foundation

extension FrameEdit {
    /// 原图: nothing done, the film off, the frame's own facts kept (above).
    func startingPoint() -> FrameEdit {
        var e = FrameEdit.default
        e.decoder = decoder
        e.rawExposureFacts = rawExposureFacts
        e.frameSeed = frameSeed
        e.filmEdge.cameraSeed = filmEdge.cameraSeed
        e.decode.lensFields = decode.lensFields
        e.decode.rawExposureTreatment = decode.rawExposureTreatment
        // Keep the camera's as-shot WB readback (`OpenFrameSession.readAsShot`), otherwise the decode's
        // writeback moves `edit.decode.temperature`/`.tint` off 5500/0 and re-enables Revert to Original.
        if decode.temperatureAsShot { e.decode.temperature = decode.temperature }
        if decode.tintAsShot { e.decode.tint = decode.tint }
        (e.params.filmStock, e.params.printStock) = (params.filmStock, params.printStock)
        e.setAppliesFilm(false)
        return e
    }

    /// Match the normalization applied by OpenFrameSession.commit to every stored edit.
    func startingPoint(for photo: PixelSize, catalog: StockCatalog = .shared) -> FrameEdit {
        startingPoint().held(to: photo, catalog: catalog)
    }
}
