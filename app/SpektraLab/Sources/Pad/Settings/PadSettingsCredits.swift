#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadSettingsCredits: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(L("Version"), value: PadBuildName.version)
            Text(L("Based on SpektraLab 2.4.2"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        NavigationLink(L("Licences and credits")) {
            Form {
                Section {
                    Text(L("The SpektraLab engine is a C++/Metal implementation derived from spektrafilm by Andrea Volpato "
                           + "(GPL-3.0-or-later)."))
                }
                Section(L("Film and paper")) {
                    Text(L("The colour film and paper profiles are from spektrafilm by Andrea Volpato, under CC BY-SA 4.0."))
                    Text(L("The black-and-white films and their paper are SpektraLab's own profiles, built from their makers' "
                           + "published data sheets, under CC BY-SA 4.0 as well."))
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            .background { AuroraBackground().ignoresSafeArea() }
            .navigationTitle(L("Licences and credits"))
        }
        NavigationLink(L("Supporters")) {
            Form {
                Section {
                    Text(L("Thank you to everyone who supports this open-source project."))
                    ForEach(SupportersPage.shipped.entries) { entry in
                        VStack(alignment: .leading) {
                            Text(verbatim: entry.name).font(.headline)
                            if let note = entry.note { Text(verbatim: note).font(.body) }
                        }
                    }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            .background { AuroraBackground().ignoresSafeArea() }
            .navigationTitle(L("Supporters"))
        }
    }
}
#endif
