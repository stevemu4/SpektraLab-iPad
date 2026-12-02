#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import UniformTypeIdentifiers

struct PadSettingsSources: View {
    @Environment(AppServices.self) private var model
    @Environment(FrameCatalog.self) private var library
    @Environment(AppRouter.self) private var router
    @State private var picking = false
    @State private var creating = false
    @State private var newName = ""
    @State private var working = false
    @State private var issue: String?
    @State private var reconnecting: LinkedFolder.ID?
    @State private var unlinking: LinkedFolder.ID?

    private var store: any MacLibraryData { model.macLibrary }
    private var sources: [MacSource] { store.sources.filter { !$0.isReadOnly } }
    // Old linked-folder records identify this special volume even when its disk is disconnected.
    private var folders: [LinkedFolder] { library.linkedFolders.filter { $0.volume != "Capture One" } }

    static func title(_ source: MacSource) -> String {
        if source.kind == .appLibrary { return L("Library") }
        // Older default catalog filenames are still valid on disk. Localize only their generated label.
        let oldDefault = "SpektraLab Catalog"
        if source.kind == .catalog, source.name == oldDefault { return L("Still catalog") }
        if source.kind == .catalog, source.name.hasPrefix(oldDefault + " "),
           let number = Int(source.name.dropFirst(oldDefault.count + 1)) {
            return L("Still catalog") + " \(number)"
        }
        return source.name
    }

    var body: some View {
        Form { rows }
            .task {
                await store.start()
                await library.recheckFolders()
                await library.pollFolders()
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder, UTType(filenameExtension: "spkcatalog", conformingTo: .package) ?? .package]) { result in
                if case .success(let url) = result { Task { await open(url) } }
            }
            .alert(L("New Catalog…"), isPresented: $creating) {
                TextField(L("Name"), text: $newName)
                Button(L("Create")) { Task { await create() } }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L("Cancel"), role: .cancel) {}
            }
            .alert(L("This library cannot be shown"), isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
                Button(L("OK"), role: .cancel) {}
            } message: { Text(issue ?? "") }
            .modifier(LinkedFolderActions(reconnecting: $reconnecting, unlinking: $unlinking))
    }

    @ViewBuilder private var rows: some View {
        Section {
            ForEach(sources) { source in
                LabeledContent {
                    Menu {
                        Button(L("Show in Library")) {
                            Task {
                                await store.select(source: source.id)
                                router.dismissCover()
                                router.toLibrary()
                            }
                        }
                        if source.kind != .appLibrary {
                            Button(L("Read Again")) { Task { await store.synchronize(source.id) } }
                            Button(L("Remove from List"), role: .destructive) { store.remove(source: source.id) }
                        }
                    } label: { Label(L("Source Actions"), systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
                } label: {
                    Text(verbatim: Self.title(source))
                    Text(status(source))
                }
            }
            Button(L("Open Catalog or Folder…")) { picking = true }
                .padSettingsPrimary().disabled(working)
            Button(L("New Catalog…")) {
                newName = MacImportSession.freeName(L("Still catalog"), in: MacCatalogActions.padDocuments)
                creating = true
            }
            .padSettingsSecondary().disabled(working)
        } header: {
            Text(L("Catalogs and folders"))
        } footer: {
            Text(L("In Files, open a catalog or folder from On My iPad › Still.")).font(.footnote)
        }

        if !folders.isEmpty {
            Section(L("Linked folders")) {
                ForEach(folders) { folder in
                    LabeledContent {
                        Menu {
                            LinkedFolderMenu(folder: folder, reconnect: { reconnecting = folder.id }, unlink: { unlinking = folder.id })
                        } label: { Label(L("Folder Actions"), systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
                    } label: {
                        Text(verbatim: folder.title)
                        Text(folder.statusLine)
                    }
                    if folder.kind == .disk {
                        Toggle(L("Keep a local copy"), isOn: Binding(
                            get: { library.linkedFolders.first { $0.id == folder.id }?.keepsLocalCopy ?? false },
                            set: { library.setKeepsLocalCopy(folder.id, $0) }
                        ))
                    }
                }
            }
        }
        Section(L("Copied-in originals")) {
            let count = library.storage.copiedInFrames + library.frames.filter { $0.source == .copiedIn }.count
            LabeledContent(L("\(count) frames"), value: Fmt.fileSize(library.storage.copiedInOriginals))
        }
    }

    private func status(_ source: MacSource) -> String {
        switch source.status {
        case .unknown: return L("Reading the library…")
        case .offline: return L("Not connected")
        case .inUse, .busy: return L("In use")
        case .failed: return L("Unavailable")
        case .ready: return source.imageCount.map { L("\(Fmt.thousands($0)) images") } ?? L("Connected")
        }
    }

    private func open(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard MacCatalogActions.isInDocuments(url) else {
            issue = L("In Files, move the folder or catalog to On My iPad › Still, then open it again.")
            return
        }
        switch MacLibraryDocuments.kind(of: url) {
        case .captureOneCatalog?, .captureOneSession?: issue = L("Choose a Still catalog or a folder of photos."); return
        default: break
        }
        working = true
        defer { working = false }
        do { _ = try await store.open(url) } catch { issue = L("The folder or catalog could not be opened.") }
    }

    private func create() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else { issue = L("Choose another catalog name."); return }
        let url = MacCatalogActions.padDocuments.appendingPathComponent(name).appendingPathExtension("spkcatalog")
        working = true
        defer { working = false }
        do { _ = try await store.newCatalog(at: url) } catch { issue = L("Choose another catalog name.") }
    }
}
#endif
