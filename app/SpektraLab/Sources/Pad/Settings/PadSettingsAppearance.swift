#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadSettingsAppearance: View {
    @AppStorage(AppAppearance.key) private var mode = AppAppearance.standard.rawValue
    @AppStorage(InterfaceScale.key) private var scale = InterfaceScale.standard.rawValue
    @AppStorage(AppBackground.lightKey) private var lightGround = ""
    @AppStorage(AppBackground.darkKey) private var darkGround = ""
    @Environment(\.colorScheme) private var scheme

    private var light: Bool { scheme == .light }
    private var ground: UInt32 {
        AppBackground.hex(from: light ? lightGround : darkGround) ?? (light ? AppBackground.lightDefault : AppBackground.darkDefault)
    }

    var body: some View {
        Form { rows }
    }

    @ViewBuilder private var rows: some View {
        Section(L("Mode")) {
            Picker(L("Mode"), selection: $mode) {
                ForEach(AppAppearance.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
        }
        Section(L("Background")) {
            ColorPicker(L("Background colour"), selection: Binding(
                get: { Color(hex: ground) },
                set: { AppBackground.choose(AppBackground.hex(of: $0), light: light) }
            ), supportsOpacity: false)
            Picker(L("Presets"), selection: Binding(get: { ground }, set: { AppBackground.choose($0, light: light) })) {
                ForEach(Array(AppBackground.presets(light: light).enumerated()), id: \.element) { index, hex in
                    Text(index == 0 ? L("Default") : AppBackground.hexString(hex)).tag(hex)
                }
                if !AppBackground.presets(light: light).contains(ground) {
                    Text(AppBackground.hexString(ground)).tag(ground)
                }
            }
            .pickerStyle(.menu)
        }
        Section {
            Picker(L("Interface scale"), selection: $scale) {
                ForEach(InterfaceScale.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("appearance.scale")
        } header: {
            Text(L("Interface scale"))
        } footer: {
            Text(L("Applies only to Develop, Edit and Crop.")).font(.footnote)
        }
    }
}
#endif
