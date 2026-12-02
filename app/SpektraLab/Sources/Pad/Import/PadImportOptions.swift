#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadImportOptions: View {
    enum FolderRequest { case sources, copy, catalog }
    @Bindable var session: MacImportSession
    let fromPhotos: Bool
    let choose: (FolderRequest) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(L("Import From")) {
                    Button { choose(.sources) } label: {
                        LabeledContent(L("Source", as: "import origin"), value: fromPhotos ? L("Photos", as: "import source") : session.pickedTitle)
                    }
                    if !fromPhotos, session.picked.contains(where: \.hasDirectoryPath) {
                        Toggle(L("Include Subfolders"), isOn: $session.includeSubfolders)
                    }
                    Toggle(L("Exclude Duplicates"), isOn: $session.excludeDuplicates)
                }
                destination
                if !session.files.isEmpty {
                    Section(L("Filters")) {
                        filterLink(L("Format"), choices: session.formatCounts.map { ($0.format, $0.count) }, selected: $session.formats) { $0 }
                        filterLink(L("Date Taken"), choices: session.dayCounts.map { ($0.day, $0.count) }, selected: $session.days, title: Self.day)
                    }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            .background { AuroraBackground().ignoresSafeArea() }
            .navigationTitle(L("Import Options")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
    }

    private var destination: some View {
        Section {
            Picker(L("Catalog"), selection: $session.destination) {
                ForEach(session.destinations) { source in
                    Text(PadSettingsSources.title(source)).tag(Optional(MacImportSession.Destination.source(source.id)))
                }
                Text(L("New Catalog…")).tag(Optional(MacImportSession.Destination.newCatalog))
            }.pickerStyle(.menu)
            if session.destination == .newCatalog {
                TextField(L("Name"), text: $session.newCatalogName)
                Button { choose(.catalog) } label: {
                    LabeledContent(L("Where"), value: MacExportFolder.place(session.newCatalogFolder))
                }
            }
            if fromPhotos {
                LabeledContent(L("File handling"), value: L("Copy into Still"))
            } else {
                Picker(L("File handling"), selection: Binding(get: { session.placement }, set: { placement in
                    if placement == .copyToFolder, session.copyFolder == nil { choose(.copy) }
                    else { session.placement = placement }
                })) {
                    Text(L("Copy into Still")).tag(MacImportSession.Placement.intoLibrary)
                    Text(L("Copy to Folder")).tag(MacImportSession.Placement.copyToFolder)
                }.pickerStyle(.segmented)
                if session.placement == .copyToFolder {
                    Button { choose(.copy) } label: {
                        LabeledContent(L("Folder"), value: session.copyFolder.map { MacExportFolder.place($0) } ?? L("Choose a Folder…"))
                    }
                }
            }
        } header: { Text(L("Import To")) } footer: {
            if !fromPhotos, session.placement == .copyToFolder || session.destination == .newCatalog {
                Text(L("Choose a folder in On My iPad › Still."))
            }
        }
    }

    private func filterLink(_ label: String, choices: [(String, Int)], selected: Binding<Set<String>>,
                            title: @escaping (String) -> String) -> some View {
        NavigationLink {
            Form {
                Section {
                    ForEach(choices, id: \.0) { item in
                        Toggle(isOn: Binding(get: { selected.wrappedValue.contains(item.0) }, set: { on in
                            if on { selected.wrappedValue.insert(item.0) } else { selected.wrappedValue.remove(item.0) }
                        })) {
                            LabeledContent(title(item.0), value: item.1.formatted())
                        }
                    }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            .background { AuroraBackground().ignoresSafeArea() }
            .navigationTitle(label).navigationBarTitleDisplayMode(.inline)
        } label: { LabeledContent(label, value: selected.wrappedValue.isEmpty ? L("All") : selected.wrappedValue.count.formatted()) }
    }

    private static func day(_ key: String) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return L("No Date") }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Language.shared.current.locale))
    }
}
#endif
