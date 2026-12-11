//  DarkroomRail.swift — Still's darkroom: everything that goes through the engine, in the order it is done.
//
//  1.x v4 (2026-09-26, `65fcb18a`) drew the darkroom as one rail — Film, Print, Crop, Enlarger — with Latitude at
//  the top of the other, and its rule was that **the rail a control is on says what moving it costs** (ARCHITECTURE
//  §A.1). 2.x kept every one of those controls but split them over Develop's two steps (Film & Paper, Format) and,
//  on the iPad, over a dock of trays. Still puts them back on one rail, top to bottom:
//
//    宽容度 Latitude · 胶片 Film (+ 胶片曝光) · 相纸 Paper · 相纸显影 Paper Development · 放大机 Enlarger ·
//    尺寸 Size · 片边 Film Edge · 日期后背 Date Back · 移除防光晕 · 效果 Effects ·
//    裁剪 Crop · 解码 Decode (白平衡 · 曲线 · 高动态范围)
//
//  Materials first, because they are what the owner changes most and watches the picture for; the decode last,
//  because it is set once a frame and left. Everything on it is Layer 1: a develop or a reprint. Layer 2 is the
//  other rail (`FinishRail`).
//
//  **The rail draws nothing of its own that the column does not already have.** Latitude is `LatitudeCard`, the
//  Enlarger `EnlargerGroup`, the format column `FramePanel` / `FilmEdgeColumn` / `wideFormatTail`, Decode
//  `DecodeSection` — each with its own fold, kept where it already was (`DevelopPanelPrefs`). What is new is the
//  order, the film and paper lists (`StockList`), Film Exposure's place (`FilmExposureRow`) and the crop's row.
//  The parts that live on the develop page (the format column, Decode, the crop's way in) are handed in by the
//  page (`DevelopWorkspace.darkroomRail`), so the rail never reaches into the page's navigation: it does not
//  set `pageNavigation.step` to make a panel appear, which is what tied the iPad's trays to the Mac's steps.

import SwiftUI

struct DarkroomRail: View {
    let session: OpenFrameSession
    let frame: LibraryFrame
    /// 尺寸 · 片边 · 日期后背 · 移除防光晕 · 效果, as the page lays them (`darkroomFormatColumn`).
    let format: AnyView
    /// 解码, without Film Exposure and the Enlarger (both are higher up the rail).
    let decode: DecodeSection
    /// The negative's crop, in place where the page can host it; nil where there is none (a pair's whole piece).
    let crop: (() -> Void)?
    /// The status line at the rail's foot; nil with film emulation off.
    let status: DevelopStatus?
    /// Told as any control here is touched: the page lets go of the original it was showing.
    var showEdit: () -> Void = {}

    @AppStorage("still.rail.latitude.folded") private var latitudeFolded = false
    @Environment(\.railDensity) private var density

    private var catalog: StockCatalog { .shared }
    private var params: FilmParams { session.edit.params }
    private var applies: Bool { session.edit.appliesFilm }

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                latitude
                filmSection
                FilmExposureRow(session: session, editing: showEdit)
                paperSection
                PaperDevelopmentGroup(session: session, editing: showEdit)
                EnlargerGroup(session: session, indent: 0, rule: true)
                format
                cropRow
                decode
                if let status { StatusFoot(status: status) }
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.automatic)
        .accessibilityIdentifier("still.darkroomRail")
    }

    // MARK: 宽容度

    /// The scene against what this film and paper hold, on the stop axis (`spk_scene_latitude`): 1.x's first
    /// card, the reading 配光 and Film Exposure are judged against. It folds to its line.
    private var latitude: some View {
        LatitudeCard(readout: session.latitude.readout, note: session.latitude.note,
                     showsPlacement: false, collapsed: $latitudeFolded)
            .frame(height: latitudeFolded ? 30 : 76)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .rowEnabled(applies)
            .accessibilityIdentifier("still.latitude")
    }

    // MARK: 胶片 · 相纸

    private var filmSection: some View {
        RailSection(title: L("Film"), id: "film", rule: true) {
            RailReadout(text: filmReadout)
        } content: {
            StockList(session: session, frame: frame, material: .film, picked: { _ in showEdit() },
                      maxHeight: listHeight)
        }
    }

    private var paperSection: some View {
        RailSection(title: L("Paper"), id: "paper") {
            RailReadout(text: paperReadout)
        } content: {
            StockList(session: session, frame: frame, material: .paper, picked: { _ in showEdit() },
                      maxHeight: listHeight)
        }
        .rowEnabled(applies)
    }

    /// Each list's window in the rail: about seven rows on the iPad, twelve on the Mac, so Film Exposure, the paper
    /// and the Enlarger stay a short scroll from the film. Each list scrolls inside it and opens on the chosen row.
    private var listHeight: CGFloat { density == .touch ? 308 : 364 }

    private var filmReadout: String {
        guard applies else { return L("No Film") }
        return catalog.stock(params.filmStock)?.shortName ?? params.filmStock
    }

    private var paperReadout: String {
        guard applies else { return "—" }
        let chosen = StockPreviewRules.chosenPaper(params, catalog)
        if chosen == StockPreviewCard.noPaper { return L("No Paper") }
        if chosen == StockPreviewCard.digitalIntermediate { return L("Digital Intermediate") }
        if chosen.isEmpty { return "—" }
        return catalog.stock(chosen)?.shortName ?? chosen
    }

    // MARK: 裁剪

    /// The negative's crop (Develop's: the engine's cut, before the film). One row: its name and the way in. The
    /// finished picture's crop is the other rail's (`FinishRail`): two crops, two questions (ARCHITECTURE §7.1).
    private var cropRow: some View {
        VStack(spacing: 0) {
            FoldRule()
            HStack(spacing: 8) {
                Text(L("Crop"))
                    .font(density == .touch ? .subheadline.weight(.semibold) : Theme.Font.ui(12.5, .semibold))
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                Button {
                    showEdit()
                    crop?()
                } label: {
                    Label(L("Adjust Crop"), systemImage: "crop")
                        .font(density == .touch ? .subheadline.weight(.semibold) : Theme.Font.ui(12, .medium))
                        .padding(.horizontal, density == .touch ? 12 : 8)
                        .frame(minHeight: density == .touch ? 36 : 22)
                        .background(Theme.card, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(crop == nil)
                .accessibilityIdentifier("still.crop.open")
            }
            .padding(.horizontal, 16)
            .frame(minHeight: max(FoldHeader<EmptyView, EmptyView>.height, density.rowHeight))
        }
        .rowEnabled(crop != nil)
    }
}
