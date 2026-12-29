#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import UniformTypeIdentifiers

/// The iPad library is a quiet contact sheet: views switch in a popover anchored to the library title,
/// leaving desktop folder trees and catalog management out of the browsing surface.
struct PadLibraryWorkspace<Grid: View>: View {
    let store: any MacLibraryData
    let browser: MacLibraryBrowser
    let openSettings: (SettingsPage?) -> Void
    let open: (MacImage) -> Void
    let openCollection: (MacCollection) -> Void
    var makePair: (([MacImage]) -> Void)? = nil
    var makeDouble: (([MacImage]) -> Void)? = nil
    @ViewBuilder let grid: (Bool) -> Grid

    @Environment(AppServices.self) private var model
    @Environment(FrameCatalog.self) private var library
    @State private var studio: PadStudioStore?
    @State private var choosingView = false
    @State private var countingTrash = false
    @State private var selecting = false
    @State private var searching = false
    @FocusState private var searchFocus: Bool
    @State private var panel: Panel?
    @State private var failure: String?
    @State private var cachedEditedCount: Int?
    @State private var directImporting = false
    @State private var importProgressText: String?
    @State private var toast: LibraryToast?
    @State private var toastDismissTask: Task<Void, Never>?
    private struct LibraryToast: Equatable {
        let id = UUID()
        let text: String
        let undoTrashIDs: [MacImage.ID]?
    }
    private enum ImportSource: String { case photos, files }
    @AppStorage("pad.library.lastImport") private var lastImport: ImportSource = .photos
    private enum Panel: String, Identifiable { case filters, info; var id: Self { self } }
    private enum CoreView { case all, edited, trash }

    private var allImagesCollection: MacCollection? { store.tree.fixed.first { $0.kind == .allImages } }
    private var trashCollection: MacCollection? { store.tree.fixed.first { $0.kind == .trash } }
    private var selectedCollection: MacCollection? { store.tree.find(store.selectedCollectionID) }
    private var isTrashView: Bool { selectedCollection?.kind == .trash }
    private var isAllPhotosScope: Bool { selectedCollection?.kind == .allImages }
    private var isEditedView: Bool { isAllPhotosScope && store.query.developedOnly }
    private var isAllPhotosView: Bool { isAllPhotosScope && !store.query.developedOnly }
    private var editedCount: Int? { isAllPhotosScope ? store.facets.developed : cachedEditedCount }
    private var currentTitle: String {
        if isEditedView { return L("Edited Photos") }
        if isAllPhotosView { return L("All Photos") }
        if isTrashView { return L("Trash") }
        return selectedCollection.map(MacWords.title) ?? L("Library")
    }
    private var subtitleText: String {
        let photos = L("\(store.total.formatted()) photos")
        if store.sources.count > 1, let source = store.selectedSource {
            return PadSettingsSources.title(source) + " · " + photos
        }
        return photos
    }
    private var hasExtraFilters: Bool {
        !browser.search.isEmpty || store.query != store.clearedPadFilters
    }

    var body: some View {
        Group {
            if !store.images.isEmpty { grid(selecting) } else { emptyState }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { titleMenu; Spacer(minLength: 8); tools }.fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 6) { titleMenu; tools }
                }
                if searching || !browser.search.isEmpty { searchBar }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let banner = activeBanner {
                    toastCapsule(banner)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if selecting { selectionBar }
            }
            .animation(.easeOut(duration: 0.2), value: activeBanner)
        }
        .foregroundStyle(Theme.text)
        .background(AuroraBackground().ignoresSafeArea())
        .onChange(of: searchFocus) { _, on in browser.typing = on }
        .onChange(of: MacLibraryActions.shared.discardGeneration) { _, _ in
            if selecting {
                selecting = false
                browser.selectNone()
            }
        }
        .onChange(of: store.facets.developed, initial: true) { _, count in
            if isAllPhotosScope { cachedEditedCount = count }
        }
        .onChange(of: store.selectedCollectionID) { _, _ in
            selecting = false
            if isAllPhotosScope { cachedEditedCount = store.facets.developed }
        }
        .onChange(of: store.selectedSourceID) { _, _ in
            selecting = false
            cachedEditedCount = nil
        }
        .onChange(of: store.query) { _, _ in if selecting { browser.selectNone() } }
        .fullScreenCover(item: $studio) { PadProofStudio(lab: $0) }
        .sheet(item: $panel) { panel in
            NavigationStack {
                MacLibrarySidebar(store: store, browser: browser, rows: store.images, openSettings: openSettings,
                                  open: { image in self.panel = nil; open(image) },
                                  openCollection: openCollection, touchDetails: true)
                    .navigationTitle(panel == .filters ? L("Filters") : L("Info"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button { self.panel = nil } label: {
                                Text(L("Done")).frame(minWidth: 48, minHeight: 44).contentShape(Rectangle())
                            }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
        }
        .alert(L("This library cannot be shown"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button(L("OK")) { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private var titleMenu: some View {
        Button { choosingView = true } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(currentTitle)
                        .font(.title.bold()).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.down.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .font(.title3)
                        .foregroundStyle(Theme.onAuroraSecondary)
                }
                HStack(spacing: 6) {
                    Text(subtitleText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.onAuroraSecondary)
                        .lineLimit(1).truncationMode(.middle)
                    if hasExtraFilters {
                        Image(systemName: "line.3.horizontal.decrease.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(Theme.accent)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(minWidth: 48, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pad.library.sources")
        .popover(isPresented: $choosingView, arrowEdge: .top) {
            ViewThatFits(in: .vertical) {
                collectionRows.fixedSize(horizontal: false, vertical: true)
                ScrollView { collectionRows }
            }
            .frame(width: 328)
            .frame(maxHeight: 450)
            .fixedSize(horizontal: false, vertical: true)
            .presentationCompactAdaptation(.popover)
        }
    }

    private var collectionRows: some View {
        let albums = flatten(store.tree.user)
        return VStack(alignment: .leading, spacing: 0) {
            if let all = allImagesCollection {
                viewRow(L("All Photos"), symbol: "photo.on.rectangle", count: all.imageCount, selected: isAllPhotosView) { selectCore(.all) }
                viewRow(L("Edited Photos"), symbol: "slider.horizontal.3", count: editedCount, selected: isEditedView) { selectCore(.edited) }
            }
            if let trash = trashCollection {
                viewRow(L("Trash"), symbol: "trash", count: trash.imageCount, selected: isTrashView) { selectCore(.trash) }
            }
            if !albums.isEmpty {
                groupTitle(L("Albums"))
                ForEach(albums) { album in
                    viewRow(MacWords.title(album), symbol: MacWords.symbol(album), count: album.imageCount,
                            selected: store.selectedCollectionID == album.id && !store.query.developedOnly) {
                        selecting = false
                        Task {
                            if store.query.developedOnly {
                                var q = store.query
                                q.developedOnly = false
                                await store.apply(q)
                            }
                            await store.select(collection: album.id)
                        }
                    }
                    .disabled(!album.isSupported)
                }
            }
            if store.sources.count > 1 {
                groupTitle(L("Catalogs"))
                ForEach(store.sources) { source in
                    viewRow(PadSettingsSources.title(source), symbol: MacWords.symbol(source.kind), count: nil,
                            selected: store.selectedSourceID == source.id) { Task { await store.select(source: source.id) } }
                }
            }
        }
        .padding(10)
    }

    private func groupTitle(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func viewRow(_ title: String, symbol: String, count: Int?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            choosingView = false
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 26)
                Text(title).font(.title3.weight(.medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if let count { Text(count.formatted()).font(.body.monospacedDigit()).foregroundStyle(.secondary) }
                Image(systemName: "checkmark").font(.body.bold()).opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(selected ? Color.accentColor.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(count.map { $0.formatted() } ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var tools: some View {
        HStack(spacing: 2) {
            if !isTrashView {
                Button {
                    studio = PadStudioStore(model, catalog: store, rows: store.images,
                                            selection: selecting ? browser.picked(in: store.images) : [])
                } label: {
                    Label(selecting ? "编排" : "印样", systemImage: "square.grid.3x3")
                        .font(.callout.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 44)
                        .background(Theme.panel, in: Capsule())
                }
                .accessibilityIdentifier("still.studio.open")
            }
            Button {
                searching.toggle()
                if searching { searchFocus = true } else { searchFocus = false; browser.search = "" }
            } label: { toolIcon("magnifyingglass") }
            .accessibilityLabel(L("Search"))
            Menu {
                Menu(L("Sort")) {
                    ForEach(MacImageQuery.Sort.allCases, id: \.self) { sort in
                        Button { change { $0.sort = sort } } label: {
                            if store.query.sort == sort { Label(MacWords.sort(sort), systemImage: "checkmark") } else { Text(MacWords.sort(sort)) }
                        }
                    }
                    Divider()
                    Button { change { $0.descending.toggle() } } label: {
                        Label(store.query.descending ? L("Descending") : L("Ascending"), systemImage: store.query.descending ? "arrow.down" : "arrow.up")
                    }
                }
                Button { browser.navigator = .filters; panel = .filters } label: { Label(L("Filters"), systemImage: "line.3.horizontal.decrease") }
                Button { browser.navigator = .info; panel = .info } label: { Label(L("Info"), systemImage: "info.circle") }
                    .disabled(browser.primary(store.images) == nil)
                Divider()
                Button { openSettings(nil) } label: { Label(L("Settings"), systemImage: "gearshape") }
            } label: { toolIcon("ellipsis") }
            .accessibilityLabel(L("More"))
            if !store.images.isEmpty || selecting {
                Button {
                    selecting.toggle(); browser.selectNone()
                } label: {
                    Text(selecting ? L("Done") : L("Select")).font(.headline).padding(.horizontal, 12)
                        .frame(minWidth: 52, minHeight: 44)
                        .foregroundStyle(selecting ? Theme.onAccent : Theme.text)
                        .background(selecting ? Theme.accentFill : Color.clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("pad.library.select")
            }
            if isTrashView {
                if (trashCollection?.imageCount ?? 0) > 0 && store.padCanDiscard {
                    Button(role: .destructive) {
                        Task {
                            guard !countingTrash, let source = store.selectedSourceID, let trash = trashCollection else { return }
                            countingTrash = true
                            defer { countingTrash = false }
                            do {
                                let ids = try await store.padTrashIDs(source: source, collection: trash.id)
                                guard source == store.selectedSourceID, trash.id == store.selectedCollectionID else { return }
                                MacLibraryActions.shared.askDiscardIDs(ids, store: store)
                            } catch { failure = error.localizedDescription }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if countingTrash {
                                ProgressView().controlSize(.small).tint(.white)
                            } else {
                                Image(systemName: "trash")
                            }
                            Text(L("Empty Trash"))
                        }
                        .font(.headline)
                        .foregroundStyle(.white).padding(.horizontal, 16).frame(minWidth: 48, minHeight: 44)
                        .background(Color.red.opacity(0.9), in: Capsule()).contentShape(Rectangle())
                    }
                    .disabled(countingTrash)
                    .accessibilityIdentifier("pad.library.emptyTrash")
                }
            } else {
                Menu {
                    if lastImport == .files {
                        importChoice(.files); importChoice(.photos)
                    } else {
                        importChoice(.photos); importChoice(.files)
                    }
                } label: {
                    Label(L("Import"), systemImage: "plus").font(.headline)
                        .foregroundStyle(Theme.onAccent).padding(.horizontal, 16).frame(minWidth: 48, minHeight: 44)
                        .background(Theme.accentFill, in: Capsule()).contentShape(Rectangle())
                }
                .menuOrder(.fixed)
                .disabled(directImporting || browser.importFinding || browser.importAsked).accessibilityIdentifier("mac.library.import")
            }
        }
        .padding(4)
        .padGlass(in: Capsule())
        .fixedSize().buttonStyle(.plain)
    }

    private func toolIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 19, weight: .medium)).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private func importChoice(_ source: ImportSource) -> some View {
        Button { chooseImport(source) } label: {
            Label(source == .photos ? L("Photos") : L("Files or memory card"),
                  systemImage: source == .photos ? "photo.on.rectangle" : "folder")
        }
        .accessibilityIdentifier("pad.library.import." + source.rawValue)
    }

    private func chooseImport(_ source: ImportSource) {
        searchFocus = false
        lastImport = source
        switch source {
        case .photos:
            directImportFromPhotos()
        case .files:
            browser.askImport(store) {
                await PadDocumentPicker.pick(types: [.image, .rawImage, .folder], multiple: true)
            }
        }
    }

    /// Direct one-step Photos import: reads copies out of Apple Photos without ever touching system originals,
    /// copies them straight into Still's catalog, skips duplicates, and shows a quiet summary toast.
    private func directImportFromPhotos() {
        guard !directImporting, !browser.importFinding, !browser.importAsked else { return }
        directImporting = true
        Task {
            defer {
                directImporting = false
                importProgressText = nil
            }
            let urls = await PadPhotosPicker.pick(multiple: true) { done, total in
                importProgressText = L("Preparing \(done.formatted()) / \(total.formatted())…")
            }
            guard let urls, !urls.isEmpty else { return }
            defer { PadPhotosImport.discard(urls) }
            do {
                let target: MacSource
                switch MacImportSession.defaultDestination(store) {
                case .source(let id):
                    guard let existing = store.sources.first(where: { $0.id == id }) else {
                        throw MacLibraryError.noSource
                    }
                    target = existing
                case .newCatalog:
                    importProgressText = L("Creating catalog…")
                    let folder = MacCatalogActions.pictures
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let name = MacImportSession.freeName(L("Still catalog"), in: folder)
                    target = try await store.newCatalog(named: name, in: folder)
                }

                importProgressText = L("Importing \(urls.count.formatted()) photos…")
                let items: [MacImportFile] = await Task.detached(priority: .userInitiated) {
                    urls.map { MacImportFile(url: $0, header: MacHeaders.readIfReadable($0)) }
                }.value

                var added = 0
                var existingCount = 0
                var failedCount = 0
                var done = 0
                var album: String?
                for start in stride(from: 0, to: items.count, by: MacImportSession.chunkSize) {
                    let chunk = Array(items[start..<min(start + MacImportSession.chunkSize, items.count)])
                    importProgressText = L("Importing \(done.formatted()) / \(items.count.formatted())")
                    let result = try await store.importChunk(chunk, into: target.id, copyIntoLibrary: true, album: album)
                    added += result.added
                    existingCount += result.existing
                    failedCount += result.failed.count
                    album = album ?? result.album
                    done += chunk.count
                }
                browser.search = ""
                await store.showImport(in: target.id, album: album)
                showToast(directImportSummary(added: added, existing: existingCount, failed: failedCount))
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func directImportSummary(added: Int, existing: Int, failed: Int) -> String {
        if added > 0 && existing == 0 && failed == 0 {
            return added == 1 ? L("Imported 1 photo") : L("Imported \(added.formatted()) photos")
        }
        var parts: [String] = []
        if added > 0 {
            parts.append(added == 1 ? L("Imported 1 photo") : L("Imported \(added.formatted()) photos"))
        }
        if existing > 0 {
            parts.append(existing == 1 ? L("1 already in Still") : L("\(existing.formatted()) already in Still"))
        }
        if failed > 0 {
            parts.append(L("\(failed.formatted()) skipped"))
        }
        return parts.isEmpty ? L("No pictures were found.") : parts.joined(separator: " · ")
    }

    private struct ActiveBanner: Equatable {
        var text: String
        var busy: Bool
        var undoTrashIDs: [MacImage.ID]?
    }

    private var activeBanner: ActiveBanner? {
        if let importProgressText {
            return ActiveBanner(text: importProgressText, busy: true, undoTrashIDs: nil)
        }
        if let toast {
            return ActiveBanner(text: toast.text, busy: false, undoTrashIDs: toast.undoTrashIDs)
        }
        if let notice = MacLibraryActions.shared.notice {
            return ActiveBanner(text: notice.said, busy: false, undoTrashIDs: nil)
        }
        return nil
    }

    private func showToast(_ text: String, undoTrashIDs: [MacImage.ID]? = nil) {
        toastDismissTask?.cancel()
        let next = LibraryToast(text: text, undoTrashIDs: undoTrashIDs)
        toast = next
        toastDismissTask = Task {
            try? await Task.sleep(for: .seconds(undoTrashIDs == nil ? 3.5 : 5.0))
            if !Task.isCancelled && toast?.id == next.id {
                toast = nil
            }
        }
    }

    private func toastCapsule(_ banner: ActiveBanner) -> some View {
        HStack(spacing: 10) {
            if banner.busy {
                ProgressView().controlSize(.small)
            }
            Text(banner.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.text)
                .lineLimit(2)
            if let undoIDs = banner.undoTrashIDs, !undoIDs.isEmpty {
                Button {
                    toast = nil
                    toastDismissTask?.cancel()
                    Task {
                        do { try await store.setTrashed(false, for: undoIDs) }
                        catch { failure = error.localizedDescription }
                    }
                } label: {
                    Text(L("Undo"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pad.library.toast.undo")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .padGlass(in: Capsule())
        .padding(.horizontal, 16)
        .accessibilityIdentifier("pad.library.toast")
    }

    private var searchBar: some View {
        @Bindable var browser = browser
        return HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim)
            TextField(L("Search"), text: $browser.search).textInputAutocapitalization(.never)
                .autocorrectionDisabled().focused($searchFocus).submitLabel(.search)
            Button { browser.search = ""; searching = false; searchFocus = false } label: { toolIcon("xmark.circle.fill") }
                .accessibilityLabel(L("Close"))
        }.padding(.leading, 14).padGlass(in: Capsule())
    }

    @ViewBuilder private var emptyState: some View {
        VStack(spacing: 16) {
            if let working = store.activity.working {
                ProgressView().tint(Theme.text); Text(L(shown: working)).foregroundStyle(Theme.onAuroraSecondary)
            } else if let problem = store.activity.problem {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(Theme.accent)
                Text(L("This library cannot be shown")).font(.title2.bold())
                Text(L(shown: problem)).foregroundStyle(Theme.onAuroraSecondary)
                Button { openSettings(.sources) } label: { Text(L("Sources")).frame(minWidth: 48, minHeight: 46).contentShape(Rectangle()) }
            } else if hasExtraFilters {
                Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(Theme.dim)
                Text(L("No image matches the filters.")).font(.title3.bold())
                Button {
                    browser.search = ""
                    change { $0 = store.clearedPadFilters }
                } label: { Text(L("Clear Filters")).foregroundStyle(Theme.text).frame(minWidth: 48, minHeight: 46).contentShape(Rectangle()) }
            } else if isEditedView {
                Image(systemName: "slider.horizontal.3").font(.system(size: 44, weight: .light)).foregroundStyle(Theme.onAuroraSecondary).accessibilityHidden(true)
                Text(L("No edited photos yet")).font(.title2.bold())
                Text(L("Photos you open or edit in Develop appear here.")).foregroundStyle(Theme.onAuroraSecondary)
                Button { selectCore(.all) } label: {
                    Text(L("View All Photos")).font(.headline).padding(.horizontal, 18).frame(minHeight: 48)
                        .foregroundStyle(Theme.onAccent).background(Theme.accentFill, in: Capsule()).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.top, 4)
            } else if isTrashView {
                Image(systemName: "trash").font(.system(size: 44, weight: .light)).foregroundStyle(Theme.onAuroraSecondary).accessibilityHidden(true)
                Text(L("Trash is empty")).font(.title2.bold())
                Text(L("Removed photos appear here until you put them back or delete them.")).foregroundStyle(Theme.onAuroraSecondary)
            } else {
                Image(systemName: "photo.stack").font(.system(size: 48, weight: .light)).foregroundStyle(Theme.onAuroraSecondary).accessibilityHidden(true)
                Text(store.sources.isEmpty ? L("Import your first photos") : L("No photos in this collection.")).font(.title2.bold())
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { emptyImportButtons }
                    VStack(spacing: 6) { emptyImportButtons }
                }.padding(.top, 4)
            }
        }
        .padding(20).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var emptyImportButtons: some View {
        Button { chooseImport(.photos) } label: {
            Label(L("Photos"), systemImage: "photo.on.rectangle").font(.headline).padding(.horizontal, 16).frame(minHeight: 48)
                .foregroundStyle(Theme.onAccent).background(Theme.accentFill, in: Capsule()).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("pad.library.photos")
        Button { chooseImport(.files) } label: {
            Label(L("Files or memory card"), systemImage: "folder").font(.headline).padding(.horizontal, 16).frame(minHeight: 48)
                .background(Theme.card, in: Capsule()).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("pad.library.files")
    }

    private var selectionBar: some View {
        let picked = browser.picked(in: store.images)
        let count = picked.count
        return HStack(spacing: 10) {
            Text(L("\(count.formatted()) selected")).font(.headline).monospacedDigit()
            Spacer(minLength: 0)
            Button { Task {
                let collection = store.selectedCollectionID, source = store.selectedSourceID, query = store.query
                await store.loadAll()
                guard selecting, collection == store.selectedCollectionID, source == store.selectedSourceID, query == store.query else { return }
                browser.selectAll(store.images)
            } } label: { Text(L("Select All")).frame(minWidth: 48, minHeight: 46).contentShape(Rectangle()) }
            if isTrashView {
                Button {
                    MacLibraryActions.shared.putBack(picked, store: store)
                    selecting = false
                    browser.selectNone()
                } label: {
                    Label(L("Put Back"), systemImage: "arrow.uturn.backward").font(.headline).padding(.horizontal, 12).frame(minWidth: 48, minHeight: 46)
                        .contentShape(Rectangle())
                }.disabled(count == 0).accessibilityIdentifier("pad.library.putBack")
                Button(role: .destructive) {
                    MacLibraryActions.shared.askDiscard(picked, store: store)
                } label: {
                    Label(L("Delete"), systemImage: "trash").font(.headline).padding(.horizontal, 12).frame(minWidth: 48, minHeight: 46)
                        .foregroundStyle(.white).background(Color.red.opacity(count == 0 ? 0.35 : 0.9), in: Capsule()).contentShape(Rectangle())
                }.disabled(count == 0 || !store.padCanDiscard).accessibilityIdentifier("pad.library.delete")
            } else {
                let canTrash = MacLibraryActions.canMoveToPadTrash(picked, store: store)
                Button(role: .destructive) {
                    let ids = picked.map(\.id)
                    let movedCount = picked.count
                    Task {
                        if await MacLibraryActions.shared.moveToPadTrash(picked, store: store) {
                            selecting = false
                            browser.selectNone()
                            let msg = movedCount == 1 ? L("Moved 1 photo to Trash") : L("Moved \(movedCount.formatted()) photos to Trash")
                            showToast(msg, undoTrashIDs: ids)
                        }
                    }
                } label: {
                    Image(systemName: "trash").font(.headline).frame(width: 46, height: 46).contentShape(Rectangle())
                        .foregroundStyle(canTrash ? .red : Theme.dim)
                }
                .disabled(!canTrash)
                .accessibilityLabel(L("Move to Trash"))
                .accessibilityIdentifier("pad.library.trash")
                Menu {
                    if let makePair {
                        Section(L("Combine")) {
                            MacCombineItems(chosen: picked, makeDouble: makeDouble, makePair: makePair)
                        }
                    }
                    if library.clipboard != nil {
                        Button {
                            MacLibraryActions.shared.pasteSettings(onto: picked, store: store, model: model)
                        } label: {
                            Label(count > 1 ? L("Paste Settings to \(count)") : L("Paste Settings"), systemImage: "doc.on.clipboard")
                        }
                    }
                    Divider()
                    MacVariantItems(chosen: picked)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3.weight(.medium))
                        .frame(width: 46, height: 46).contentShape(Rectangle())
                        .foregroundStyle(count == 0 ? Theme.dim : Theme.text)
                }
                .disabled(count == 0)
                .accessibilityLabel(L("More"))
                .accessibilityIdentifier("pad.library.selectionMore")
                Button { browser.exportAsked = true } label: {
                    Label(L("Export"), systemImage: "square.and.arrow.up").font(.headline).padding(.horizontal, 14).frame(minWidth: 48, minHeight: 46)
                        .foregroundStyle(Theme.onAccent).background(Theme.accentFill, in: Capsule()).contentShape(Rectangle())
                }.disabled(count == 0).accessibilityIdentifier("pad.library.export")
            }
        }
        .padding(.leading, 18).padding(.trailing, 5).padding(.vertical, 5)
        .frame(maxWidth: 680).padGlass(in: Capsule())
        .padding(.horizontal, 16).padding(.vertical, 6)
    }

    private func flatten(_ items: [MacCollection]) -> [MacCollection] {
        items.flatMap { [$0] + flatten($0.children) }
    }

    private func selectCore(_ target: CoreView) {
        selecting = false
        Task {
            let wantDeveloped = (target == .edited)
            let targetID: MacCollection.ID? = switch target {
            case .all, .edited: allImagesCollection?.id ?? store.tree.defaultSelection
            case .trash: trashCollection?.id
            }
            if let targetID, store.selectedCollectionID != targetID {
                await store.select(collection: targetID)
            }
            if store.query.developedOnly != wantDeveloped {
                var q = store.query
                q.developedOnly = wantDeveloped
                await store.apply(q)
            }
        }
    }

    private func change(_ update: (inout MacImageQuery) -> Void) {
        var query = store.query; update(&query); Task { await store.apply(query) }
    }
}

struct PadLibraryContactSheet<MenuItems: View>: View {
    let store: any MacLibraryData
    let rows: [MacImage]
    let browser: MacLibraryBrowser
    let selecting: Bool
    @State private var opening: MacImage.ID?
    @ViewBuilder let menu: (MacImage) -> MenuItems

    private var showsFileNames: Bool { !browser.search.isEmpty || !store.query.text.isEmpty }

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = geo.size.width < 600 ? 16 : 24
            let gap = PadSheetMetrics.columnGap
            let width = max(1, geo.size.width - 2 * inset)
            let count = max(1, Int((width + gap) / (PadSheetMetrics.minCell + gap)))
            let side = max(1, floor((width - CGFloat(count - 1) * gap) / CGFloat(count)))
            ScrollViewReader { reader in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: count), spacing: PadSheetMetrics.rowGap) {
                        ForEach(rows) { image in
                            let selected = selecting && browser.selection.contains(image.id)
                            Button {
                                choose(image)
                            } label: {
                                VStack(alignment: .leading, spacing: PadSheetMetrics.captionGap) {
                                    PadPhotoTile(image: image, side: side, selected: selecting ? selected : nil)
                                        .overlay {
                                            if opening == image.id {
                                                ProgressView().tint(Theme.text).padding(10).background(Theme.panel, in: Circle())
                                            }
                                        }
                                    tileCaption(image)
                                }.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).contextMenu { menu(image) }.id(image.id)
                            .accessibilityLabel(image.fileName).accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("mac.library.cell")
                            .onAppear { if image.id == rows.last?.id, store.hasMore { Task { await store.loadMore() } } }
                        }
                    }
                    // Select mode: a sideways swipe chooses a run of pictures (`PadSwipeSelect.swift`). The whole grid,
                    // gaps included, takes the swipe; the points it reads are the grid's own, inside the padding.
                    .contentShape(Rectangle())
                    .padSwipeSelect(enabled: selecting,
                                    geometry: PadSheetGeometry(width: width, columns: count,
                                                               cellHeight: PadSheetMetrics.cellHeight(side: side)),
                                    rows: rows, browser: browser)
                    .padding(inset)
                }
                .onChange(of: browser.scrollTarget) { _, id in if let id { reader.scrollTo(id); browser.scrollTarget = nil } }
                .onChange(of: count, initial: true) { _, n in browser.columns = n }
            }
        }
    }

    @ViewBuilder private func tileCaption(_ image: MacImage) -> some View {
        let film = image.develop?.film
        let hasBadges = showsFileNames || film != nil || image.rating > 0 || image.colorLabel != nil || image.variantCount > 1
        if hasBadges {
            HStack(spacing: 5) {
                if showsFileNames {
                    Text(image.fileName).font(.caption.weight(.medium)).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                } else if let film {
                    Image(systemName: "film").font(.caption2).foregroundStyle(Theme.onAuroraSecondary)
                    Text(film).font(.caption.weight(.medium)).foregroundStyle(Theme.onAuroraSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if image.variantCount > 1 {
                    Text("\(image.variantNumber)/\(image.variantCount)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.onAuroraSecondary)
                }
                if image.rating > 0 {
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.onAuroraSecondary)
                    Text(String(image.rating)).font(.caption.monospacedDigit()).foregroundStyle(Theme.onAuroraSecondary)
                }
                if let tag = image.colorLabel {
                    Circle().fill(MacWords.color(tag.rawValue) ?? Theme.dim).frame(width: 8, height: 8)
                }
            }
            .frame(height: PadSheetMetrics.captionHeight)
        } else {
            Color.clear.frame(height: PadSheetMetrics.captionHeight).accessibilityHidden(true)
        }
    }

    private func choose(_ image: MacImage) {
        guard opening == nil else { return }
        browser.click(image.id, command: selecting, shift: false, in: rows)
        guard !selecting else { return }
        if image.isTrashed || store.tree.find(store.selectedCollectionID)?.kind == .trash { return }
        opening = image.id
        browser.lastOpened = image.id
        Task {
            defer { opening = nil }
            do { try await store.openInDevelop(image.id) }
            catch {
                MacLibraryActions.shared.refusalTitle = L("This picture cannot be opened")
                MacLibraryActions.shared.refusal = error.localizedDescription
            }
        }
    }
}

/// The same thumbnail renderer used by the desktop and the import preview, with the whole shot fitted inside the tile.
struct PadPhotoTile: View {
    let image: MacImage
    let side: CGFloat
    let selected: Bool?

    var body: some View {
        let box = CGSize(width: side, height: side * PadSheetMetrics.pictureRatio)
        MacBrowserThumbnail(image: image, picture: box)
            .frame(width: box.width, height: box.height).background(Theme.pictureBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                if selected == true {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.selectionFrame, lineWidth: 3)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let selected {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3.weight(.semibold)).symbolRenderingMode(.monochrome)
                        .foregroundStyle(Theme.text)
                        .padding(3).background(Theme.panel, in: Circle()).padding(7)
                        .accessibilityHidden(true)
                }
            }
    }
}
#endif
