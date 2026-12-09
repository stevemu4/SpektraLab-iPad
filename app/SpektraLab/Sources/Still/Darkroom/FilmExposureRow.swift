//  FilmExposureRow.swift — 胶片曝光, under the film it exposes.
//
//  1.x kept Film Exposure on the right rail's Input / Camera; 2.x put it in Decode's first part. Still puts it
//  under the film list, where the owner reaches for it straight after choosing a film and before 配光, and takes
//  it out of Decode in the rail (`DecodeSection.parts`). The binding is the touch tray's (`PadStockTray`,
//  Build 17): the frame's `exposure_compensation_ev`, or on a half-frame pair the picked half's own exposure
//  through the piece, so a pair's two halves are still exposed one at a time.

import SwiftUI

struct FilmExposureRow: View {
    let session: OpenFrameSession
    /// Told as a drag or a reset begins: the host lets go of a held original.
    var editing: () -> Void = {}
    @Environment(AppServices.self) private var model
    @Environment(\.railDensity) private var density

    private var pair: HalfFramePair? { FeatureFlags.halfFramePair ? session.pair : nil }

    var body: some View {
        VStack(spacing: 4) {
            if let pair { targetPicker(pair) }
            exposureRow
        }
        .rowEnabled(session.edit.appliesFilm)
    }

    /// On a pair: which of its frames the slider exposes, or both.
    private func targetPicker(_ pair: HalfFramePair) -> some View {
        let targets = HalfFramePair.Layer.allCases.filter { $0 == .film || pair.pickedSide($0) != nil }
        return SegmentedSwitch(options: targets,
                               selection: Binding(get: { targets.contains(session.layer) ? session.layer : .film },
                                                  set: { session.pick($0) }),
                               title: { $0 == .film ? L("both frames") : pair.title($0) },
                               height: density == .touch ? 44 : 28, track: Theme.card)
            .padding(.horizontal, 12)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("Film Exposure"))
            .accessibilityIdentifier("still.film.exposure.target")
    }

    private var binding: Binding<Double> {
        if let pair, let side = pair.pickedSide(session.layer) {
            let id = session.frameID
            return Binding(
                get: { session.pair?[side]?.exposureEV ?? 0 },
                set: { ev in
                    editing()
                    model.changePair(id) { piece, look in piece.exposure(ev, of: side, look: &look.params) }
                }
            )
        }
        return Binding(
            get: { session.edit.params.exposureCompensationEV },
            set: { ev in
                editing()
                session.binding(\.params.exposureCompensationEV).wrappedValue = ev
            }
        )
    }

    private var exposureRow: some View {
        let side = pair?.pickedSide(session.layer)
        let range: ClosedRange<Double> = side == nil ? -8...8 : HalfFramePair.exposureRange
        let atRest = abs(binding.wrappedValue) < 0.0001
        let target = pair.map { piece in side.map { piece.title(.init($0)) } ?? L("both frames") }
        let label = [L("Film Exposure"), target].compactMap { $0 }.joined(separator: Fmt.dot)
        return HStack(spacing: 6) {
            ValueSlider(
                title: L("Film Exposure"),
                value: binding,
                range: range,
                rest: 0,
                step: 0.1,
                text: { Fmt.signed($0) + " EV" },
                detentAtRest: true,
                labelWidth: density == .touch ? 74 : 92,
                fieldWidth: density == .touch ? 72 : 64,
                onEditingChanged: { active in
                    if active { editing() }
                    session.editing(.shoot)(active)
                }
            )
            .accessibilityLabel(label)
            .accessibilityIdentifier("still.film.exposure")
            Button {
                editing()
                session.editing(.shoot)(true)
                binding.wrappedValue = 0
                session.editing(.shoot)(false)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: density == .touch ? 13 : 11, weight: .semibold))
                    .frame(width: density == .touch ? 34 : 22, height: density == .touch ? 38 : 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(atRest)
            .opacity(atRest ? Theme.disabledOpacity : 1)
            .accessibilityLabel(L("Reset") + " " + label)
            .accessibilityIdentifier("still.film.exposure.reset")
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
    }
}
