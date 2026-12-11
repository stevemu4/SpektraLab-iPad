//  DevelopWorkspace+Darkroom.swift — what the develop page hands Still's rails.
//
//  The rails are views of their own (`DarkroomRail`, `FinishRail`); the parts that only the page can make — the
//  format column under its pair or double, Decode with the camera's white balance the page kept, the two crops'
//  ways in, the status line — are made here, on the page, and handed over. Both hosts call these: the iPad's
//  editor (`PadTouchEditor`) and, next, the Mac's window (`MainWindowLayout`).

import SwiftUI

extension DevelopWorkspace {
    /// 尺寸 · 片边 · 日期后背 · 移除防光晕 · 效果: Develop › Format's column as the wide window laid it (`panel`'s
    /// `.format`), whose sections each fold on their own. On a half-frame pair the piece's own panel; on a double its
    /// section over the sizes. All of it is the film's: greyed with film emulation off.
    var darkroomFormatColumn: some View {
        VStack(spacing: 0) {
            if let pair {
                PairPiecePanel(session: session, frame: frame, pair: pair)
            } else {
                if let double = session.double { DoublePieceSection(session: session, frame: frame, double: double) }
                FramePanel(session: session, frame: frame, v5: true, wide: true)
            }
            if let filmEdgeColumn { filmEdgeColumn }
            wideFormatTail
        }
        .rowEnabled(session.edit.appliesFilm)
    }

    /// The darkroom rail for this page. `openLayers` is where White Balance's link goes on a pair or a double (its
    /// white balance is each picture's, picked on the Layers rail).
    func darkroomRail(openLayers: @escaping () -> Void = {}) -> DarkroomRail {
        var decode = decodeSection(openWhiteBalanceLayer: openLayers)
        decode.parts = [.whiteBalance, .curve]
        decode.includesEnlarger = false
        // The Mac's status is the info strip's, under the picture (`macInfoStrip`): no second one at the rail's foot.
        #if targetEnvironment(macCatalyst)
        let foot: DevelopStatus? = nil
        #else
        let foot = developStatusFoot
        #endif
        return DarkroomRail(session: session, frame: frame, format: AnyView(darkroomFormatColumn), decode: decode,
                            crop: negativeCropAction, status: foot, showEdit: { original = false })
    }

    /// The finish rail for this page: Layer 2, and the finished picture's crop.
    func finishRail() -> FinishRail {
        FinishRail(session: session, state: $adjustState, printCrop: finishedCropAction, showEdit: { original = false })
    }

    /// The negative's crop, whichever surface the page last stood on: a photograph's crop before the film; on a pair
    /// or a double, the placing of the picture its Layers rail has picked (`cropAction`'s Develop branch); nil on a
    /// pair's whole piece.
    var negativeCropAction: (() -> Void)? {
        let piece = session.layerPiece
        if piece.isSingle { return { openCrop() } }
        let has: (UUID) -> Bool = { model.library.frame($0) != nil }
        guard let target = LayerRules.arranges(session.layerPick, piece: piece, last: LayersStage.shared.lastExposure[frame.id],
                                               has: has) else { return nil }
        return {
            session.pick(row: target)
            LayersStage.shared.arranging = .init(frame: frame.id, pick: target)
        }
    }

    /// The finished picture's crop (`FrameEdit.printCrop`): a photograph's and a double's; a pair's finished picture
    /// is not cut (`ExportService`: `!frame.isPair`).
    var finishedCropAction: (() -> Void)? {
        if case .pair = session.layerPiece { return nil }
        return { openPrintCrop() }
    }
}
