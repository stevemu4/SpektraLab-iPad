#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import UniformTypeIdentifiers

/// The iPad library is a contact sheet. Collections are chosen on demand, leaving all the space for the photographs.
struct PadLibraryWorkspace<Grid: View>: View {
    let store: any MacLibraryData
    let browser: MacLibraryBrowser
    let openSettings: (SettingsPage?) -> Void
    let open: (MacImage) -> Void
    let openCollection: (MacCollection) -> Void
    @ViewBuilder let grid: (Bool) -> Grid

    @Environment(AppServices.self) private var model
    @State private var selecting = false
    @State private var searching = false
    @FocusState private var searchFocus: Bool
    @State private var panel: Panel?
    @State private var failure: String?
    @State private var sourceAction: SourceAction?
    private enum ImportSource: String { case photos, files }
    @AppStorage("pad.library.lastImport") private var lastImport: ImportSource = .photos
    private enum SourceAction { case create, open, manage }
    private enum Panel: String, Identifiable { case sources, filters, info; var id: Self { self } }

    var body: some View {
        Group {
            if !store.images.isEmpty { grid(selecting) } else { emptyState }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { title; Spacer(minLength: 8); tools }.fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 4) { title; tools }
                }
                if searching || !browser.search.isEmpty { searchBar }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selecting { selectionBar }
        }
        .foregroundStyle(Theme.text)
        .background(AuroraBackground().ignoresSafeArea())
        .onChange(of: searchFocus) { _, on in browser.typing = on }
        .onChange(of: store.selectedCollectionID) { _, _ in selecting = false }
        .onChange(of: store.selectedSourceID) { _, _ in selecting = false }
        .onChange(of: store.query) { _, _ in if selecting { browser.selectNone() } }
        .sheet(item: $panel, onDismiss: performSourceAction) { panel in
            NavigationStack {
                Group { switch panel {
                case .sources: sources.navigationTitle(L("Sources"))
                case .filters, .info:
                    MacLibrarySidebar(store: store, browser: browser, rows: store.images, openSettings: openSettings,
                                      open: { image in self.panel = nil; open(image) },
                                      openCollection: openCollection, touchDetails: true)
                        .navigationTitle(panel == .filters ? L("Filters") : L("Info"))
                } }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button { self.panel = nil } label: { Text(L("Done")).frame(minWidth: 48, minHeight: 44).contentShape(Rectangle()) } } }
            }
            .presentationDragIndicator(.visible)
        }
        .alert(L("This library cannot be shown"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button(L("OK")) { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private var title: some View {
        Button { panel = .sources } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(store.tree.find(store.selectedCollectionID).map(MacWords.title) ?? L("Library"))
                        .font(.title.bold()).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Theme.onAuroraSecondary)
                }
                if let source = store.selectedSource {
                    Text(source.name + " · " + L("\(store.total.formatted()) images"))
                        .font(.subheadline).foregroundStyle(Theme.onAuroraSecondary).lineLimit(1).truncationMode(.middle)
                }
            }
            .frame(minWidth: 48, minHeight: 48, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("pad.library.sources")
    }

    private var tools: some View {
        HStack(spacing: 2) {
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
                Button { MacLibraryGo.putOnLightTable(selecting ? browser.picked(in: store.images) : [], model: model) } label: { Label(L("Light Table"), systemImage: "rectangle.on.rectangle") }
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
            .disabled(browser.importFinding || browser.importAsked).accessibilityIdentifier("mac.library.import")
        }
        .padding(4)
        .padGlass(in: Capsule())
        .fixedSize().buttonStyle(.plain)
    }

    private func toolIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 20, weight: .medium)).frame(width: 44, height: 44).contentShape(Rectangle())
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
        browser.askImport(store) {
            lastImport = source
            switch source {
            case .photos: return await PadPhotosPicker.pick(multiple: true)
            case .files: return await PadDocumentPicker.pick(types: [.image, .rawImage, .folder], multiple: true)
            }
        }
    }

    private var searchBar: some View {
        @Bindable var browser = browser
        return HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim)
            TextField(L("Search"), text: $browser.search).textInputAutocapitalization(.never)
                .autocorrectionDisabled().focused($searchFocus).submitLabel(.search)
            Button { browser.search = ""; searching = false; searchFocus = false } label: { toolIcon("xmark.circle.fill") }
                .accessibilityLabel(L("Close"))
        }.padding(.leading, 14).background(Theme.card, in: Capsule())
    }

    @ViewBuilder private var emptyState: some View {
        VStack(spacing: 16) {
            if let working = store.activity.working {
                ProgressView().tint(Theme.text); Text(L(shown: working)).foregroundStyle(Theme.onAuroraSecondary)
            } else if let problem = store.activity.problem {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(Theme.accent)
                Text(L("This library cannot be shown")).font(.title2.bold())
                Text(L(shown: problem)).foregroundStyle(Theme.onAuroraSecondary)
                Button { panel = .sources } label: { Text(L("Sources")).frame(minWidth: 48, minHeight: 46).contentShape(Rectangle()) }
            } else if store.query.isFiltered || !browser.search.isEmpty {
                Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(Theme.dim)
                Text(L("No image matches the filters.")).font(.title3.bold())
                Button { browser.search = ""; change { $0 = $0.cleared } } label: { Text(L("Clear Filters")).foregroundStyle(Theme.text).frame(minWidth: 48, minHeight: 46).contentShape(Rectangle()) }
            } else {
                Image(systemName: "photo.stack").font(.system(size: 48, weight: .light)).foregroundStyle(Theme.onAuroraSecondary).accessibilityHidden(true)
                Text(store.sources.isEmpty ? L("Import your first photos") : L("No images in this collection.")).font(.title2.bold())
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
        let count = browser.selection.count
        return HStack(spacing: 10) {
            Text(L("\(count.formatted()) selected")).font(.headline).monospacedDigit()
            Spacer(minLength: 0)
            Button { Task {
                let collection = store.selectedCollectionID, source = store.selectedSourceID, query = store.query
                await store.loadAll()
                guard selecting, collection == store.selectedCollectionID, source == store.selectedSourceID, query == store.query else { return }
                browser.selectAll(store.images)
            } } label: { Text(L("Select All")).frame(minWidth: 48, minHeight: 46).contentShape(Rectangle()) }
            Button { browser.exportAsked = true } label: {
                Label(L("Export"), systemImage: "square.and.arrow.up").font(.headline).padding(.horizontal, 12).frame(minWidth: 48, minHeight: 46)
                    .foregroundStyle(Theme.onAccent).background(Theme.accentFill, in: Capsule()).contentShape(Rectangle())
            }.disabled(count == 0).accessibilityIdentifier("pad.library.export")
        }
        .padding(.leading, 18).padding(.trailing, 5).padding(.vertical, 5)
        .frame(maxWidth: 600).padGlass(in: Capsule())
        .padding(.horizontal, 16).padding(.vertical, 6)
    }

    private var sources: some View {
        List {
            Section(L("Sources")) {
                ForEach(store.sources) { source in
                    Button { Task { await store.select(source: source.id) } } label: {
                        sourceRow(title: source.name, symbol: MacWords.symbol(source.kind), selected: store.selectedSourceID == source.id)
                    }
                }
                Button { sourceAction = .create; panel = nil } label: { Label(L("New Catalog…"), systemImage: "plus").frame(minWidth: 48, minHeight: 44).contentShape(Rectangle()) }
                Button { sourceAction = .open; panel = nil } label: { Label(L("Open Catalog or Folder…"), systemImage: "folder").frame(minWidth: 48, minHeight: 44).contentShape(Rectangle()) }
                Button { sourceAction = .manage; panel = nil } label: { Label(L("Settings"), systemImage: "gearshape").frame(minWidth: 48, minHeight: 44).contentShape(Rectangle()) }
            }
            if !store.tree.all.isEmpty {
                Section(L("Catalog Collections")) {
                    ForEach(store.tree.all) { collection in
                        Button { panel = nil; Task { await store.select(collection: collection.id) } } label: {
                            sourceRow(title: MacWords.title(collection), symbol: MacWords.symbol(collection), selected: store.selectedCollectionID == collection.id)
                        }.disabled(!collection.isSupported)
                        .contextMenu { Button(L("Open in Develop")) { panel = nil; openCollection(collection) } }
                    }
                }
            }
        }
    }

    private func performSourceAction() {
        let pending = sourceAction
        sourceAction = nil
        switch pending {
        case .create: Task { failure = await MacCatalogActions.newCatalog(store) }
        case .open: Task {
            guard let url = await MacOpenPanel.chooseLibrary() else { return }
            do { _ = try await store.open(url) } catch { failure = error.localizedDescription }
        }
        case .manage: openSettings(.sources)
        case nil: break
        }
    }

    private func sourceRow(title: String, symbol: String, selected: Bool) -> some View {
        HStack { Label(title, systemImage: symbol); Spacer(); if selected { Image(systemName: "checkmark") } }
            .frame(minHeight: 44).contentShape(Rectangle()).foregroundStyle(Theme.text)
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

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = geo.size.width < 600 ? 14 : 20
            let gap: CGFloat = 12
            let width = max(1, geo.size.width - 2 * inset)
            let count = max(1, Int((width + gap) / (152 + gap)))
            let side = max(1, floor((width - CGFloat(count - 1) * gap) / CGFloat(count)))
            ScrollViewReader { reader in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: count), spacing: 18) {
                        ForEach(rows) { image in
                            let selected = selecting && browser.selection.contains(image.id)
                            Button {
                                choose(image)
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    PadPhotoTile(image: image, side: side, selected: selecting ? selected : nil)
                                        .overlay {
                                            if opening == image.id {
                                                ProgressView().tint(Theme.text).padding(10).background(Theme.panel, in: Circle())
                                            }
                                        }
                                    HStack(spacing: 5) {
                                        Text(image.fileName).font(.subheadline.weight(.medium)).lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 0)
                                        if image.rating > 0 {
                                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.onAuroraSecondary)
                                            Text(String(image.rating)).font(.caption.monospacedDigit())
                                        }
                                        if let tag = image.colorLabel { Circle().fill(MacWords.color(tag.rawValue) ?? Theme.dim).frame(width: 8, height: 8) }
                                    }
                                }.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).contextMenu { menu(image) }.id(image.id)
                            .accessibilityLabel(image.fileName).accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("mac.library.cell")
                            .onAppear { if image.id == rows.last?.id, store.hasMore { Task { await store.loadMore() } } }
                        }
                    }.padding(inset)
                }
                .onChange(of: browser.scrollTarget) { _, id in if let id { reader.scrollTo(id); browser.scrollTarget = nil } }
                .onChange(of: count, initial: true) { _, n in browser.columns = n }
            }
        }
    }

    private func choose(_ image: MacImage) {
        guard opening == nil else { return }
        browser.click(image.id, command: selecting, shift: false, in: rows)
        guard !selecting else { return }
        opening = image.id
        browser.lastOpened = image.id
        Task {
            defer { opening = nil }
            do { try await store.openInDevelop(image.id) }
            catch { MacLibraryActions.shared.refusal = error.localizedDescription }
        }
    }

}

/// The same thumbnail renderer used by the desktop and the import preview, with the whole shot fitted inside the tile.
struct PadPhotoTile: View {
    let image: MacImage
    let side: CGFloat
    let selected: Bool?

    var body: some View {
        let box = CGSize(width: side, height: side * 0.80)
        MacBrowserThumbnail(image: image, picture: box)
            .frame(width: box.width, height: box.height).background(Theme.pictureBackground)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay { if selected == true { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.selectionFrame, lineWidth: 3) } }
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
