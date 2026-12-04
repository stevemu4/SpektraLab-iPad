#if !targetEnvironment(macCatalyst)
import SwiftUI

enum PadAdjustCategory: String, CaseIterable, Identifiable {
    case light, colour, curve, optics
    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: L("Light", as: "adjustment group")
        case .colour: L("Colour", as: "adjustment group")
        case .curve: L("Curve")
        case .optics: L("Lens", as: "the edit section")
        }
    }

    var tools: [AdjustTool] {
        switch self {
        case .light: [.brightness, .contrast, .tone]
        case .colour: [.temperature, .vibrance, .saturation, .hsl, .wheels, .channel]
        case .curve: [.curve]
        case .optics: [.lens]
        }
    }
}

enum PadColourSubtab: String, CaseIterable, Identifiable {
    case basic, hsl, wheels, channels
    var id: String { rawValue }

    var title: String {
        switch self {
        case .basic: L("White Balance")
        case .hsl: "HSL"
        case .wheels: L("Colour Wheels")
        case .channels: L("Channels")
        }
    }
}

/// Unified iPad Layer 2 & Optics grading panel: replaces both the old 8-slider stub and the duplicate Advanced › Adjust menu.
struct PadAdjustPanel: View {
    let session: OpenFrameSession
    @Binding var category: PadAdjustCategory
    @Binding var colourSubtab: PadColourSubtab
    @Binding var state: AdjustState
    let side: Bool
    let showEdit: () -> Void

    private static let lightControls: [Layer2Control] = [
        .exposure, .brightness, .contrast, .highlights, .shadows, .whites, .blacks
    ]
    private static let basicColourControls: [Layer2Control] = [
        .temperature, .tint, .vibrance, .saturation
    ]

    private func categoryMoved(_ cat: PadAdjustCategory) -> Bool {
        cat.tools.contains { !session.adjustIsAtRest($0) }
    }

    private func resetCategory(_ cat: PadAdjustCategory) {
        showEdit()
        let owns = session.beginHistoryTransaction()
        for tool in cat.tools where !session.adjustIsAtRest(tool) {
            session.resetAdjust(tool)
        }
        if owns { session.endHistoryTransaction() }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(PadAdjustCategory.allCases) { item in
                        categoryPill(item)
                    }
                }
                .padding(3)
                .background(Theme.card.opacity(0.75), in: Capsule())

                Button {
                    resetCategory(category)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 36, height: 36)
                        .background(Theme.card.opacity(0.75), in: Circle())
                        .contentShape(Circle())
                }
                .disabled(!categoryMoved(category))
                .opacity(categoryMoved(category) ? 1 : Theme.disabledOpacity)
                .accessibilityLabel(L("Reset") + " " + category.title)
                .accessibilityIdentifier("ipad.editor.adjust.resetCategory")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Divider().padding(.horizontal, 12)

            ScrollView(.vertical) {
                VStack(spacing: 10) {
                    switch category {
                    case .light:
                        lightSection
                    case .colour:
                        colourSection
                    case .curve:
                        curveSection
                    case .optics:
                        LensControls(session: session)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.automatic)
        }
        .onDisappear { session.endedEdit() }
    }

    private func categoryPill(_ item: PadAdjustCategory) -> some View {
        let active = category == item
        let moved = categoryMoved(item)
        return Button {
            category = item
        } label: {
            HStack(spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(active ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if moved {
                    Circle()
                        .fill(active ? Theme.onSelection : Theme.accent)
                        .frame(width: 5, height: 5)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(active ? Theme.onSelection : Theme.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 34)
            .padding(.horizontal, 6)
            .background(active ? Theme.selection : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("ipad.editor.adjust.cat." + item.rawValue)
    }

    private var lightSection: some View {
        VStack(spacing: 4) {
            ForEach(Self.lightControls) { control in
                sliderRow(control, toolContext: control == .whites || control == .blacks || control == .highlights || control == .shadows ? .tone : .brightness)
            }
        }
        .padding(.horizontal, 14)
    }

    private var colourSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(PadColourSubtab.allCases) { sub in
                    let active = colourSubtab == sub
                    Button { colourSubtab = sub } label: {
                        Text(sub.title)
                            .font(.footnote.weight(active ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(active ? Theme.text : Theme.secondaryText)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(active ? Theme.card : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("ipad.editor.adjust.colour." + sub.rawValue)
                }
                if colourSubtab == .basic {
                    NeutralPickButton(session: session, target: .print, diameter: 32)
                }
            }
            .padding(.horizontal, 14)

            switch colourSubtab {
            case .basic:
                VStack(spacing: 4) {
                    ForEach(Self.basicColourControls) { control in
                        sliderRow(control, toolContext: control == .temperature || control == .tint ? .temperature : .saturation)
                    }
                }
                .padding(.horizontal, 14)
            case .hsl:
                HSLTool(session: session, hue: $state.hue)
                    .padding(.horizontal, 14)
            case .wheels:
                ColourWheelsTool(session: session, height: side ? 268 : 230, zone: $state.zone)
                    .padding(.horizontal, 14)
            case .channels:
                ChannelMixerTool(session: session, output: $state.output)
                    .padding(.horizontal, 14)
            }
        }
    }

    private var curveSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(CurveMode.allCases) { mode in
                    let active = state.curveMode == mode
                    Button { state.curveMode = mode } label: {
                        Text(mode.title)
                            .font(.footnote.weight(active ? .semibold : .medium))
                            .foregroundStyle(active ? Theme.text : Theme.secondaryText)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(active ? Theme.card : Color.clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)

            CurveTool(session: session, height: side ? 260 : 220, channel: $state.curveChannel, mode: state.curveMode)
                .padding(.horizontal, 10)
        }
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
