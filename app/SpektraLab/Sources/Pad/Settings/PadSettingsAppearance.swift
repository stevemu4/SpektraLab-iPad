#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadSettingsAppearance: View {
    @AppStorage(AppAppearance.key) private var mode = AppAppearance.standard.rawValue

    var body: some View {
        Form { rows }
    }

    @ViewBuilder private var rows: some View {
        Section {
            Picker(L("Mode"), selection: $mode) {
                ForEach(AppAppearance.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(L("Mode"))
        } footer: {
            Text(L("Develop, Edit, Crop, and Export always stay dark to protect colour judgment.")).font(.footnote)
        }
    }
}
#endif
