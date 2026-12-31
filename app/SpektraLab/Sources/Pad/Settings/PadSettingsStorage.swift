#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadSettingsStorage: View {
    @Environment(AppServices.self) private var model
    @Environment(FrameCatalog.self) private var library
    @State private var full = FullRenderUsage()
    @State private var folderBytes: Int64 = 0
    @State private var editions: Int64 = 0
    @State private var backups: Int64 = 0
    @State private var history: Int64?
    @State private var previews: [UUID: MacPreviewsUsage] = [:]
    @State private var confirmingHistory = false
    @State private var removal: MacSource?
    @State private var deleting = false

    private var sources: [MacSource] { model.macLibrary.sources.filter { !$0.isReadOnly && $0.previewHome != nil } }

    var body: some View {
        Form { rows }
            .task {
                library.measureStorage()
                while !Task.isCancelled {
                    full = await FullRenderUsage.measure()
                    folderBytes = await Task.detached(priority: .utility) { LibraryPreviews.measureOwn(store: LibraryHost.defaultStore).bytes }.value
                    let measured = await Task.detached(priority:.utility) {
                        let root = ImportService.root
                        return (LibraryPersistence.size(of:root.appendingPathComponent("StillStudio")),
                                LibraryPersistence.size(of:root.appendingPathComponent("Backups")))
                    }.value
                    editions = measured.0
                    backups = measured.1
                    history = await MacSettingsStorage.historyBytes(model)
                    for source in sources { previews[source.id] = await MacPreviewsUsage.measure(source.previewHome) }
                    try? await Task.sleep(for: .seconds(10))
                }
            }
            .confirmationDialog(L("Clear every picture's edit history?"), isPresented: $confirmingHistory, titleVisibility: .visible) {
                Button(L("Clear All History"), role: .destructive) { Task { history = await MacSettingsStorage.clearAllHistory(model) } }
                Button(L("Cancel"), role: .cancel) {}
            } message: { Text(L("Every edit stays as it is. Undo can no longer go back past it, in any picture.")) }
            .confirmationDialog(L("Delete this library's previews?"), isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                                titleVisibility: .visible, presenting: removal) { source in
                Button(L("Delete Previews"), role: .destructive) {
                    guard let home = source.previewHome else { return }
                    deleting = true
                    Task {
                        _ = await model.deletePreviews(of: home)
                        previews[source.id] = await MacPreviewsUsage.measure(home)
                        deleting = false
                    }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in Text(L("Previews can be generated again. Edits and originals are kept.")) }
    }

    @ViewBuilder private var rows: some View {
        let usage = library.storage
        let fullElsewhere = max(0, full.bytes - full.inOriginals - full.inPreviews - full.inCache - full.inWorkingCopies)
        Section { EditRecovery(model:model) }
        Section(L("On this iPad")) {
            LabeledContent(L("Total used"), value: Fmt.fileSize(usage.total + fullElsewhere + folderBytes + editions + backups))
                .font(.headline)
            used(L("Copied-in originals"), usage.copiedInOriginals - full.inOriginals)
            used(L("Studio versions"), editions)
            used(L("Edit backups"), backups)
            used(L("Working copies"), usage.workingCopies - full.inWorkingCopies)
            used(L("Preview copies"), usage.previewCopies - full.inPreviews)
            used(L("Folder previews"), folderBytes)
            used(L("Full-size renders"), full.bytes)
            used(L("Thumbnails and cache"), usage.cache - full.inCache)
        }
        Section {
            ForEach(MacSettingsStorage.budgets(model)) { budget in
                Picker(budget.title, selection: Binding(get: budget.kept, set: budget.set)) {
                    ForEach(Set(budget.choices + [budget.kept()]).sorted(), id: \.self) { bytes in
                        Text(verbatim: Fmt.gigabytes(bytes)).tag(bytes)
                    }
                }
                .pickerStyle(.menu)
            }
            Button(L("Clear Working Copies")) { model.clearWorkingCopies() }
                .padSettingsSecondary().disabled(usage.workingCopies <= 0)
        } header: {
            Text(L("Limits"))
        } footer: {
            Text(L("Originals copied into Still are kept when working copies are cleared.")).font(.footnote)
        }
        Section {
            LabeledContent(L("Edit History"), value: history.map(Fmt.fileSize) ?? L("Counting"))
            Button(L("Clear All History"), role: .destructive) { confirmingHistory = true }
                .disabled((history ?? 0) <= 0)
        } footer: {
            Text(L("Up to 256 undo steps per picture are kept on this iPad.")).font(.footnote)
        }
        if !sources.isEmpty {
            Section(L("Library previews")) {
                ForEach(sources) { source in
                    LabeledContent(PadSettingsSources.title(source),
                                   value: previews[source.id].map { $0.isThere ? Fmt.fileSize($0.bytes) : L("Not reachable") } ?? L("Counting"))
                    if source.id == model.macLibrary.selectedSourceID {
                        Button(L("Delete Previews"), role: .destructive) { removal = source }
                            .disabled(deleting || (previews[source.id]?.files ?? 0) == 0)
                    }
                }
            }
        }
    }

    private func used(_ title: String, _ bytes: Int64) -> some View {
        LabeledContent(title, value: Fmt.fileSize(max(0, bytes)))
    }
}
#endif
