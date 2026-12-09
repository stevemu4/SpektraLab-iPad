//  FinishRail.swift — Still's 后期: Layer 2, after the print, and the finished picture's crop.
//
//  1.x's Post-Dev tab: what follows the pointer, one GPU pass over the developed picture and no develop
//  (ARCHITECTURE §7.2). The tools are Edit › Adjust's (`AdjustTool`, `AdjustLayout`: their order and which are open,
//  kept), drawn as the iPad's Build 18 panel drew them (`PadAdjustPanel`), which this replaces on both platforms:
//  each tool a folding row with its dot, its own reset and, on Temperature, the neutral-grey picker. Below them, the
//  finished picture's crop — Edit's, not Develop's: it cuts the print, film edge and all.

import SwiftUI

struct FinishRail: View {
    let session: OpenFrameSession
    @Binding var state: AdjustState
    /// The finished picture's crop; nil where there is none (a half-frame pair).
    let printCrop: (() -> Void)?
    /// Told as any control here is touched: the page lets go of the original it was showing.
    var showEdit: () -> Void = {}
    @Environment(\.railDensity) private var density
    private var layout: AdjustLayout { .shared }

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(layout.order) { tool in
                    section(tool)
                    Divider().padding(.leading, density == .touch ? 50 : 40)
                }
                cropRow
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.automatic)
        .onDisappear { session.endedEdit() }
        .accessibilityIdentifier("still.finishRail")
    }

    private var headerHeight: CGFloat { density == .touch ? 48 : 30 }
    private var controlHeight: CGFloat { density == .touch ? 268 : AdjustControl.columnHeight }

    private func section(_ tool: AdjustTool) -> some View {
        let open = layout.isOpen(tool)
        let atRest = session.adjustIsAtRest(tool)
        return VStack(spacing: 4) {
            HStack(spacing: 2) {
                Button {
                    layout.toggle(tool)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: tool.symbol)
                            .frame(width: density == .touch ? 24 : 18)
                            .foregroundStyle(Theme.secondaryText)
                        Text(tool.title)
                            .font(density == .touch ? .body.weight(.medium) : Theme.Font.ui(12.5, .medium))
                        if !open && !atRest {
                            Circle().fill(Theme.accent).frame(width: 6, height: 6).accessibilityHidden(true)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .frame(minHeight: headerHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? L("Open") : L("Closed"))
                .accessibilityIdentifier("still.finish.tool." + tool.rawValue)
                if open && tool == .temperature {
                    NeutralPickButton(session: session, target: .print, diameter: density.buttonSide)
                }
                if open && !atRest {
                    Button {
                        showEdit()
                        session.resetAdjust(tool)
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .frame(width: density.buttonSide, height: density.buttonSide)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Reset") + " " + tool.title)
                }
            }
            if open {
                switch tool {
                case .hsl, .wheels, .channel, .curve, .lens:
                    if tool == .curve {
                        Picker(tool.title, selection: $state.curveMode) {
                            ForEach(CurveMode.allCases) { mode in Text(mode.title).tag(mode) }
                        }
                        .pickerStyle(.segmented)
                    }
                    AdjustControl(session: session, tool: tool, height: controlHeight, state: $state)
                        .padding(.bottom, 8)
                default:
                    ForEach(tool.controls) { control in sliderRow(control, in: tool) }
                }
            }
        }
        .padding(.horizontal, 14)
    }

    private func sliderRow(_ control: Layer2Control, in tool: AdjustTool) -> some View {
        ValueSlider(
            title: control.title(in: tool),
            value: Binding(
                get: { session.shownAdjustments[control] },
                set: { v in
                    showEdit()
                    session.moveEdit { $0[control] = v }
                }
            ),
            range: control.range,
            rest: control.rest,
            text: { control.text($0) + (control == .exposure ? " EV" : "") },
            track: control.track,
            detentAtRest: true,
            labelWidth: density == .touch ? 74 : 92,
            fieldWidth: density == .touch ? 68 : 64,
            onEditingChanged: { active in
                if active { showEdit(); session.beganEdit() } else { session.endedEdit() }
            }
        )
        .accessibilityIdentifier("still.finish.slider." + control.rawValue)
    }

    /// The finished picture's crop: after the print, film edge and all (`FrameEdit.printCrop`).
    private var cropRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "crop")
                .frame(width: density == .touch ? 24 : 18)
                .foregroundStyle(Theme.secondaryText)
            Text(L("Crop the finished picture"))
                .font(density == .touch ? .body.weight(.medium) : Theme.Font.ui(12.5, .medium))
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(minHeight: headerHeight)
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
        .onTapGesture {
            showEdit()
            printCrop?()
        }
        .rowEnabled(printCrop != nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("still.finish.crop")
    }
}
