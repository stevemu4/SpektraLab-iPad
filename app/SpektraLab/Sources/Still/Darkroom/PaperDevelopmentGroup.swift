//  PaperDevelopmentGroup.swift — 相纸显影, on the darkroom rail under the paper (the owner, 2026-12-11).
//
//  The paper's own development (`PrintChemistry`): contrast, highlights, shadows, developer exhaustion, and the
//  same contrast one colour layer at a time under 分通道 (By Channel). It sits between the paper and the enlarger
//  because that is the order of the work — choose the paper, decide how it is developed, then print through the
//  enlarger — and because, like both, it is the print's: a change reprints the cached negative and never re-develops
//  it.
//
//  - Each row is the one slider (`ValueSlider`), at rest at its standard (gammas 1, exhaustion 0), with its value as
//    a factor (×1.20) or a percentage.
//  - The group stands down, with the reason, where nothing is printed — film emulation off, a slide or a scanned
//    film, the Digital Intermediate — as the enlarger does (`EnlargerGroup.reason`).
//  - Folded by default (`still.rail.paperDevelopment.folded`), so the film, the paper and the enlarger stay a short
//    scroll apart; its header reads 标准 (Standard) or what was moved, and its ↺ puts everything back.
//  - On a half-frame pair it is the look's, both frames at once: the paper is developed once for the sheet.

import SwiftUI

struct PaperDevelopmentGroup: View {
    let session: OpenFrameSession
    /// Told as a drag or a reset begins: the host lets go of a held original.
    var editing: () -> Void = {}
    @AppStorage("still.rail.paperDevelopment.channels") private var channelsOpen = false
    @Environment(\.railDensity) private var density

    private var params: FilmParams { session.edit.params }
    private var chemistry: PrintChemistry { params.printChemistry }

    /// Why the paper is not developed here, or nil where a print is made.
    private var reason: String? {
        if !session.edit.appliesFilm { return L("Off with film emulation off") }
        if params.digitalIntermediate { return L("A Digital Intermediate is not printed") }
        if StockCatalog.shared.isScanned(params) { return L("A scanned film is not printed") }
        return nil
    }

    var body: some View {
        RailSection(title: L("Paper Development"), id: "paperDevelopment", foldedByDefault: true) {
            HStack(spacing: 6) {
                RailReadout(text: readout)
                RoundButton(diameter: 22, label: L("Reset") + " " + L("Paper Development"), action: reset) {
                    Icon(.reset, size: 13)
                }
                .rowEnabled(reason == nil && !chemistry.isStandard)
                .accessibilityIdentifier("still.paperDevelopment.reset")
            }
        } content: {
            VStack(spacing: 0) {
                if let reason {
                    Text(reason).font(density.noteFont).foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.bottom, 4)
                }
                Group {
                    gammaRow(L("Contrast", as: "the paper's grade"), \.contrast, id: "contrast")
                    gammaRow(L("Highlights", as: "the paper's grade"), \.highlights, id: "highlights")
                    gammaRow(L("Shadows", as: "the paper's grade"), \.shadows, id: "shadows")
                    row(L("Developer Exhaustion"), path: \.exhaustion, range: PrintChemistry.exhaustionRange, rest: 0,
                        step: 0.02, text: { String(format: "%.0f%%", $0 * 100) }, id: "exhaustion")
                    channelsToggle
                    if channelsOpen || chemistry.byChannel {
                        gammaRow(L("Red"), \.red, id: "red", step: 0.02, tint: 0xD9534F)
                        gammaRow(L("Green"), \.green, id: "green", step: 0.02, tint: 0x5CB85C)
                        gammaRow(L("Blue"), \.blue, id: "blue", step: 0.02, tint: 0x4A7FD6)
                    }
                }
                .rowEnabled(reason == nil)
            }
            .padding(.bottom, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("still.paperDevelopment")
    }

    // MARK: rows

    private func gammaRow(_ name: String, _ path: WritableKeyPath<PrintChemistry, Double>, id: String,
                          step: Double = 0.05, tint: UInt32? = nil) -> some View {
        row(name, path: path, range: PrintChemistry.gammaRange, rest: 1, step: step,
            text: { String(format: "×%.2f", $0) }, id: id,
            track: tint.map { [Theme.card, Color(hex: $0)] })
    }

    private func row(_ name: String, path: WritableKeyPath<PrintChemistry, Double>, range: ClosedRange<Double>,
                     rest: Double, step: Double, text: @escaping (Double) -> String, id: String,
                     track: [Color]? = nil) -> some View {
        let value = session.binding((\FrameEdit.params.printChemistry).appending(path: path))
        return ValueSlider(title: name, value: value, range: range, rest: rest, step: step, text: text,
                           track: track, detentAtRest: true,
                           labelWidth: density == .touch ? 74 : HighDynamicRangeGroup.labelWidth(name),
                           fieldWidth: density == .touch ? 72 : 64,
                           onEditingChanged: { down in
                               if down { editing() }
                               session.editing(.print)(down)
                           })
            .padding(.horizontal, density == .touch ? 12 : 16)
            .padding(.vertical, density == .touch ? 4 : 6)
            .accessibilityIdentifier("still.paperDevelopment." + id)
    }

    /// 分通道: the three colour layers, folded away until asked for (or until one of them is off its rest).
    private var channelsToggle: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { channelsOpen.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: density == .touch ? 12 : 10, weight: .semibold))
                    .rotationEffect(.degrees(channelsOpen || chemistry.byChannel ? 90 : 0))
                Text(L("By Channel"))
                    .font(density == .touch ? .subheadline : Theme.Font.ui(12, .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 16)
            .frame(minHeight: density == .touch ? 36 : 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(chemistry.byChannel)
        .accessibilityIdentifier("still.paperDevelopment.channels")
    }

    // MARK: header

    private var readout: String {
        guard reason == nil else { return "—" }
        let c = chemistry
        if c.isStandard { return L("Standard") }
        if c.contrast != 1 { return String(format: "%@ ×%.2f", L("Contrast", as: "the paper's grade"), c.contrast) }
        return L("Custom")
    }

    private func reset() {
        editing()
        session.editing(.print)(true)
        session.change { $0.params.printChemistry = PrintChemistry() }
        session.editing(.print)(false)
    }
}
