#if os(iOS) && !targetEnvironment(macCatalyst)
import GameController
import SwiftUI

// General: language changes here immediately; the desktop file panel's lifecycle does not apply.
// Keyboard: Space settings only matter while a hardware keyboard is connected.
// About: show the installed bundle's name and version; keep the original engine and profile credits.
// Updates: the upstream feed distributes the desktop product.
// Agents: the desktop command-line bridge is unavailable on iPad.
// Appearance: Settings follows Dynamic Type independently of the darkroom's interface scale.
// Develop: no LibRaw executable ships on iPad; the system RAW decoder is always used.
// Develop: Adobe's desktop lens-profile installer and its folders do not exist on iPad.
// Sources: Files grants folder access; desktop catalog migration and Capture One commands are omitted.
// Storage: report local data and accessible libraries, without Finder paths or Capture One instructions.
// Diagnostics: share a local archive with the system sheet instead of opening its folder.
// Diagnostics: report available memory on the device; desktop terminology is misleading here.
// Diagnostics: upstream automatic log sharing is disabled on iPad, including consent from older builds.
struct PadSettingsRoot: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.horizontalSizeClass) private var widthClass
    @State private var section: MacSettingsSection?
    @State private var visibility = NavigationSplitViewVisibility.all

    init() {
        _section = State(initialValue: MacSettingsSection(SettingsRequest.take()))
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(MacSettingsSection.allCases, id: \.self, selection: $section) { item in
                NavigationLink(value: item) {
                    Label {
                        Text(item.title).foregroundStyle(section == item ? Theme.onSelection : Theme.text)
                    } icon: {
                        Image(systemName: item.symbol).foregroundStyle(section == item ? Theme.onSelection : Theme.secondaryText)
                    }
                    .font(.body)
                }
                .accessibilityIdentifier("mac.settings.section.\(item.rawValue)")
            }
            .listStyle(.sidebar)
            .tint(Theme.selection)
            .navigationTitle(L("Settings"))
            .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 340)
            .toolbar {
                if widthClass == .compact {
                    ToolbarItem(placement: .confirmationAction) { done }
                }
            }
        } detail: {
            NavigationStack {
                selectedPage
                .id(section)
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .background { AuroraBackground().ignoresSafeArea() }
                .navigationTitle((section ?? .general).title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { done } }
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder private var selectedPage: some View {
        switch section ?? .general {
        case .general: PadSettingsGeneral()
        case .appearance: PadSettingsAppearance()
        case .develop: PadSettingsDevelop()
        case .export: PadSettingsExport()
        case .watermarks: PadSettingsWatermarks()
        case .sources: PadSettingsSources()
        case .storage: PadSettingsStorage()
        case .diagnostics: PadSettingsDiagnostics()
        }
    }

    private var done: some View {
        PadSettingsDone { router.dismissCover() }
            .accessibilityIdentifier("mac.settings.done")
    }
}

struct PadSettingsDone: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack { Text(L("Done")).foregroundStyle(Theme.onAccent) }
        }
        .padSettingsPrimary()
    }
}

extension View {
    @ViewBuilder func padSettingsPrimary() -> some View {
        if #available(iOS 26, *) {
            foregroundStyle(Theme.onAccent).buttonStyle(.glassProminent).tint(Theme.accentFill)
        } else {
            foregroundStyle(Theme.onAccent).buttonStyle(.borderedProminent).tint(Theme.accentFill)
        }
    }

    @ViewBuilder func padSettingsSecondary() -> some View {
        if #available(iOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }
}

enum PadBuildName {
    static var version: String {
        let bundle = Bundle.main
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? bundle.bundleURL.deletingPathExtension().lastPathComponent
        return name + " " + BuildFacts.current.text
    }
}

private struct PadSettingsGeneral: View {
    @Environment(AppSettings.self) private var settings
    @State private var hasKeyboard = GCKeyboard.coalesced != nil

    var body: some View {
        Form { rows }
            .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidConnect)) { _ in hasKeyboard = GCKeyboard.coalesced != nil }
            .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidDisconnect)) { _ in hasKeyboard = GCKeyboard.coalesced != nil }
    }

    @ViewBuilder private var rows: some View {
        @Bindable var settings = settings
        Section {
            Picker(L("Language"), selection: Binding(get: { Language.shared.current }, set: { Language.shared.choose($0) })) {
                ForEach(AppLanguage.allCases, id: \.self) { Text(verbatim: $0.ownName).tag($0) }
            }
            .pickerStyle(.menu)
        } footer: {
            Text(L("Still changes language immediately.")).font(.footnote)
        }

        if hasKeyboard {
            Section(L("Keyboard")) {
                Picker(L("Space bar"), selection: $settings.spaceOriginal) {
                    ForEach(AppSettings.SpaceOriginal.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }

        Section(L("About")) {
            PadSettingsCredits()
        }
    }
}
#endif
