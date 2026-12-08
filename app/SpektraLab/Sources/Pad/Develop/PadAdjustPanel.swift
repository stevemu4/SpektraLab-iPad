#if !targetEnvironment(macCatalyst)
import SwiftUI

/// The same edit tools as the desktop inspector, in a scrolling list sized for touch.
struct PadAdjustPanel: View {
    let session: OpenFrameSession
    @Binding var state: AdjustState
    let side: Bool
    let showEdit: () -> Void
    private var layout: AdjustLayout { .shared }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(layout.order) { tool in
                    section(tool)
                    Divider().padding(.leading, 50)
                }
            }
            .padding(.vertical, 4)
        }
        .onDisappear { session.endedEdit() }
    }

    private func section(_ tool: AdjustTool) -> some View {
        let open = layout.isOpen(tool)
        return VStack(spacing: 4) {
            HStack(spacing: 2) {
                Button {
                    layout.toggle(tool)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: tool.symbol).frame(width: 24).foregroundStyle(Theme.secondaryText)
                        Text(tool.title).font(.body.weight(.medium))
                        if !open && !session.adjustIsAtRest(tool) {
                            Circle().fill(Theme.accent).frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                    }
                    .frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? L("Open") : L("Closed"))
                .accessibilityIdentifier("ipad.editor.adjust.tool." + tool.rawValue)
                if open && tool == .temperature {
                    NeutralPickButton(session: session, target: .print, diameter: 44)
                }
                if open && !session.adjustIsAtRest(tool) {
                    Button {
                        showEdit()
                        session.resetAdjust(tool)
                    } label: {
                        Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(L("Reset") + " " + tool.title)
                }
            }
            if open {
                switch tool {
                case .hsl, .wheels, .channel, .curve, .lens:
                    if tool == .curve {
                        Picker(tool.title, selection: $state.curveMode) {
                            ForEach(CurveMode.allCases) { mode in Text(mode.title).tag(mode) }
                        }.pickerStyle(.segmented)
                    }
                    AdjustControl(session: session, tool: tool, height: side ? 268 : 230, state: $state)
                        .padding(.bottom, 8)
                default:
                    ForEach(tool.controls) { control in sliderRow(control, toolContext: tool) }
                }
            }
        }
        .padding(.horizontal, 14)
    }

    private func sliderRow(_ control: Layer2Control, toolContext: AdjustTool) -> some View {
        ValueSlider(
            title: control.title(in: toolContext),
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
            labelWidth: 74,
            fieldWidth: 68,
            onEditingChanged: { active in
                if active { showEdit(); session.beganEdit() } else { session.endedEdit() }
            }
        )
        .accessibilityIdentifier("ipad.editor.slider." + control.rawValue)
    }
}
#endif
