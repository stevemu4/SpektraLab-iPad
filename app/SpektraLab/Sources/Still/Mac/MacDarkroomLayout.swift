//  MacDarkroomLayout.swift — Still's develop page on the Mac: 1.x v4's window again.
//
//  1.x (2026-09-26, `65fcb18a`) was one window of three parts: the left rail "Film and Print", the picture with the
//  filmstrip under it, the right rail "Parameters". 2.x made the Mac a Capture One window — one column at the left
//  whose mode row (冲洗 · 编辑) and steps and tiles decide what it shows, the library's grid floating at the right.
//  Still puts 1.x's back, with 2.x's parts:
//
//    左 暗房 (`DarkroomRail`, Layer 1)  |  画面 · 胶片条 · 信息条  |  右 直方图 · [后期 | 图层]
//
//  - **Both rails are always there** (⌘B puts both away: the picture is the window). The left is the darkroom in the
//    order it is done; the right is what follows the print (`FinishRail`) or the layers (`LayersPanel` and the page
//    of the row picked). The window's mode row is 图库 · 暗房: there is no 冲洗 / 编辑 to switch between.
//  - **The surface follows the right rail** (`macStand`): 后期 stands on Edit › Adjust, 图层 on Develop — what the
//    bar's Reset names, and the stage a new mask is made in (冲洗 → 场景), read it. The darkroom rail reads neither.
//  - **Each rail keeps its width**: the left is the column's (`PaneDividers`, from 393 pt, as before), the right its
//    own (`still.mac.rightRailWidth`). The picture is never narrower than 400 pt.
//  - **A crop is the page's** (`InlineCrop`, as 2.x made it): its controls in the left rail's place, its picture over
//    the rest; the right rail and the strips stand aside while it is open.
//  - **The filmstrip** (`FilmstripHost`) replaces the floating browser while the page is in front
//    (`MainWindowLayout.panel` is drawn in 图库 only).

#if targetEnvironment(macCatalyst)
import SwiftUI

/// What the Mac's right rail shows.
enum MacRightPart: String, CaseIterable, Identifiable {
    case finish, layers
    var id: String { rawValue }
    var title: String {
        switch self {
        case .finish: L("Finish")
        case .layers: L("Layers")
        }
    }
}

extension DevelopWorkspace {
    /// The page (`pageBody` on the Mac).
    var stillDesktopLayout: some View {
        let cropping = inlineCrop
        let arranging = LayersStage.shared.arranging(frame.id)
        return MacDarkroomLayout(railsShown: columnShown, cropping: cropping != nil) { _ in
            OwnReads { darkroomRail(openLayers: { macRightPart = .layers }) }
        } canvas: {
            OwnReads { canvas(cropping: cropping, arranging: arranging) }.id(frame.id)
                // 配光's answer over the top of the picture; the bar's button asked (`MacDevelopActions`).
                .overlay(alignment: .top) {
                    if cropping == nil { OwnReads { AutoMeterNotice(session: session) }.padding(8) }
                }
        } foot: {
            VStack(spacing: 0) {
                FilmstripHost(frameID: frame.id, open: { id in switchFrame(to: id) })
                    .frame(height: Self.macFilmstripHeight)
                Rectangle().fill(Theme.rule).frame(height: 0.5)
                macInfoStrip.frame(height: Self.infoStripHeight)
            }
        } right: { width in
            OwnReads { macRightRail(width: width) }
        } crop: { leftWidth in
            if let cropping {
                CropScreen(frameID: frame.id, target: cropping.target,
                           inline: CropPlacement(columnWidth: leftWidth, columnTop: 0, pictureTop: 0),
                           finishes: cropping.finishes)
                    // One crop's state is never the other's: the negative's and the finished picture's are two pages.
                    .id(cropping.target == .source ? "crop.source" : "crop.finished")
            }
        }
        .onChange(of: macRightPart) { _, part in macStand(part) }
        .onChange(of: LayersStage.shared.arranging(frame.id)) { _, pick in
            if pick != nil { macRightPart = .layers }
        }
    }

    /// The Mac's filmstrip: a 44 pt cell and its padding (`Filmstrip`, `.mac` density).
    static var macFilmstripHeight: CGFloat { 62 }

    /// The page's surface under the right rail's part, as the iPad's `standOn` sets it under its rail's: 后期 on Edit ›
    /// Adjust, 图层 on Develop. Leaving 图层 puts the mask tools down and 摆放 away, and picks 胶片 back (a pair keeps
    /// its pick: its frames are the rows).
    func macStand(_ part: MacRightPart) {
        original = false
        switch part {
        case .finish:
            MaskTools.shared.putDown()
            LayersStage.shared.arranging = nil
            if pair == nil { session.pick(row: .film) }
            session.show(.edit)
            session.pageNavigation.tool = .adjust
        case .layers:
            session.show(.develop)
        }
    }

    /// The right rail: the histogram, the part picker, and the part.
    func macRightRail(width: CGFloat) -> some View {
        GeometryReader { geo in
            let histogram = HistogramPanel.height()
            VStack(spacing: 0) {
                // The frame's: it holds its session's histogram while shown (`HistogramPanel.holder`).
                histogramPanel.frame(height: histogram, alignment: .top).id(frame.id)
                MacRightPartPicker(part: Binding(get: { macRightPart }, set: { macRightPart = $0 }),
                                   moved: { macPartMoved($0) })
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                FoldRule()
                switch macRightPart {
                case .finish:
                    finishRail()
                case .layers:
                    macLayersRail(width: width, room: max(geo.size.height - histogram - 44, 220))
                }
            }
        }
        .layerSheets(session: session, frame: frame)
    }

    /// 图层: the rows, then the page of the row picked (a picture, a mask, a watermark), or 摆放's column. With 胶片
    /// picked there is no page under the rows: 胶片's controls are the darkroom's, on the left.
    private func macLayersRail(width: CGFloat, room: CGFloat) -> some View {
        let piece = session.layerPiece
        let rows = LayersPanel.height(piece, session: session)
        let arranging = LayersStage.shared.arranging(frame.id)
        return VStack(spacing: 0) {
            LayersPanel(session: session, frame: frame).frame(height: rows, alignment: .top)
            Group {
                if let arranging {
                    ArrangeColumn(session: session, frame: frame, pick: arranging)
                } else if session.layerPick != .film {
                    columnPanel(width: width, room: max(room - rows, 160))
                } else {
                    Spacer(minLength: 0)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .clipped()
        }
        .animation(.easeOut(duration: 0.18), value: rows)
    }

    /// Whether a part holds anything off its rest: its dot on the picker.
    private func macPartMoved(_ part: MacRightPart) -> Bool {
        switch part {
        case .finish:
            return AdjustTool.allCases.contains { !session.adjustIsAtRest($0) }
        case .layers:
            return !session.layerPiece.isSingle || !(session.maskLayers?.items.isEmpty ?? true)
                || !session.edit.watermarks.isEmpty
        }
    }
}

/// 后期 · 图层, the right rail's own row: drawn as the window's mode row is (`MacModeSwitch`), a card capsule with the
/// part in front wearing the selection, and a dot on a part that holds something while it is not in front.
private struct MacRightPartPicker: View {
    @Binding var part: MacRightPart
    let moved: (MacRightPart) -> Bool

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MacRightPart.allCases) { p in
                let on = part == p
                Button { part = p } label: {
                    HStack(spacing: 4) {
                        Text(p.title)
                            .font(Theme.Font.ui(12.5, on ? .semibold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Circle().fill(Theme.accent).frame(width: 5, height: 5)
                            .opacity(moved(p) && !on ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(on ? Theme.onSelection : Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background { if on { Capsule().fill(Theme.selection) } }
                    .padding(.horizontal, 2)
                    .frame(height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("still.mac.right." + p.rawValue)
            }
        }
        .background { Capsule().fill(Theme.card).frame(height: 28) }
    }
}

/// Where the page's parts go: the left rail, the picture over its strips, the right rail; a crop over all of it. The
/// widths are kept: the left is the column's (`PaneDividers`), the right its own.
struct MacDarkroomLayout<Left: View, Canvas: View, Foot: View, Right: View, Crop: View>: View {
    /// ⌘B: both rails in, or both away (a crop keeps the left's room for its controls).
    let railsShown: Bool
    let cropping: Bool
    @ViewBuilder let left: (CGFloat) -> Left
    @ViewBuilder let canvas: () -> Canvas
    @ViewBuilder let foot: () -> Foot
    @ViewBuilder let right: (CGFloat) -> Right
    @ViewBuilder let crop: (CGFloat) -> Crop

    @AppStorage("still.mac.rightRailWidth") private var rightWidth: Double = 320
    /// The right rail's widths: from 280 pt (Adjust's sliders and their numbers) to 480.
    private static var rightRange: ClosedRange<CGFloat> { 280...480 }
    /// The picture's least width beside the rails.
    private static var leastPicture: CGFloat { 400 }

    var body: some View {
        GeometryReader { geo in
            let splits = PaneDividers.shared
            let showsLeft = railsShown || cropping
            let leftWidth: CGFloat = showsLeft ? splits.column(in: geo.size.width) : 0
            let showsRight = railsShown && !cropping
            let rightRoom = geo.size.width - leftWidth - Self.leastPicture
            let rightUpper = max(Self.rightRange.lowerBound, min(Self.rightRange.upperBound, rightRoom))
            let rightShown: CGFloat = showsRight ? CGFloat(rightWidth).clamped(to: Self.rightRange.lowerBound...rightUpper) : 0
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    if showsLeft {
                        Group {
                            if cropping { Color.clear } else { left(leftWidth) }
                        }
                        .frame(width: leftWidth)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .background(Theme.background)
                        Rectangle().fill(Theme.wall).frame(width: 1)
                    }
                    VStack(spacing: 0) {
                        canvas()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if !cropping { foot() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if showsRight {
                        Rectangle().fill(Theme.wall).frame(width: 1)
                        right(rightShown)
                            .frame(width: rightShown)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .background(Theme.background)
                    }
                }
                // The lines are dragged (`DividerGrip`): the left's as the column's always was, the right's leftwards.
                if showsLeft && !cropping {
                    DividerGrip(way: .sideways, value: leftWidth, range: PaneDividers.columnRange(in: geo.size.width),
                                grows: 1, label: L("Column width"),
                                set: { splits.columnWidth = $0 }, ended: { splits.save() })
                        .frame(width: DividerGrip.reach, height: geo.size.height)
                        .offset(x: leftWidth + 0.5 - DividerGrip.reach / 2)
                }
                if showsRight {
                    DividerGrip(way: .sideways, value: rightShown, range: Self.rightRange.lowerBound...rightUpper,
                                grows: -1, label: L("Column width"),
                                set: { rightWidth = Double($0) }, ended: {})
                        .frame(width: DividerGrip.reach, height: geo.size.height)
                        .offset(x: geo.size.width - rightShown - 1 + 0.5 - DividerGrip.reach / 2)
                }
                if cropping {
                    crop(leftWidth)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
    }
}
#endif
