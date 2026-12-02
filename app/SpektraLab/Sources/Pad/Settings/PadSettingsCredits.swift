#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

/// About › Version, with the provenance in one line under it. The owner chose (2026-12-02) not to show the
/// licence and supporters pages in the app: the repository carries them. The one line stays because it is
/// the attribution the engine's GPL-3.0 and the profiles' CC BY-SA 4.0 ask a shown copy to keep.
struct PadSettingsCredits: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(L("Version"), value: PadBuildName.version)
            Text(L("Based on SpektraLab 2.4.2. Engine derived from spektrafilm by Andrea Volpato (GPL-3.0); film and paper profiles under CC BY-SA 4.0."))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
#endif
