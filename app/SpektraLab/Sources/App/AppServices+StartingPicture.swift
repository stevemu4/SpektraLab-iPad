//  AppServices+StartingPicture.swift — the render behind `StartingPictures`: a RAW's starting point, at the page's
//  preview size, in a job of its own (`EngineRouter.prepareStart`), as an exposure of a double alone is
//  (`developAlone`).

import CoreGraphics

extension AppServices {
    /// Have the starting point's picture of `frame` made, for *Original* and Compare. Nothing for a frame that is not
    /// a single RAW, and nothing again while one of the same key is here or on its way.
    func wantStartingPicture(_ frame: LibraryFrame, edit: FrameEdit) {
        StartingPictures.shared.want(frame, edit: edit) { [weak self] in
            await self?.developStart(frame, edit: edit)
        }
    }

    private func developStart(_ frame: LibraryFrame, edit: FrameEdit) async -> CGImage? {
        let start = edit.startingPoint()
        let longEdge = frame.previewDevelopLongEdge(start)
        let job = RenderJob(frameID: EngineRouter.startSession(frame.id), kind: .canvasDevelop, tier: .live,
                            canvas: frame.originalSize.scaled(toLongEdge: longEdge), layers: [.shoot],
                            what: "starting point", decodesOriginal: true, original: darkroom.decodeSize(frame), opens: nil,
                            rawDecode: true)
        guard darkroom.prepareStart(job, frame: frame, edit: edit, longEdge: longEdge) else { return nil }
        let jobID = scheduler.submit(job)
        let outcome = await scheduler.outcome(of: jobID)
        defer { darkroom.forget(jobID) }
        guard case .finished = outcome else { return nil }
        return darkroom.takeAlone(jobID)
    }
}
