#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

// Capture One sources are read-only and cannot be import destinations on iPad.
// In-place import is unavailable: the session releases the Files picker grant when it closes.
// Photos hands over temporary files: folder recursion and copying to a second folder do not apply.
// A new catalog and a custom copy folder are supported inside Still's Documents directory.
struct PadImportPage: View {
    @Bindable var session: MacImportSession
    let cancel: () -> Void
    let done: () -> Void
    let choose: (PadImportOptions.FolderRequest) -> Void

    @State private var omitted = Set<MacImage.ID>()
    @State private var options = false
    @State private var optionsDetent: PresentationDetent = .large
    @State private var initialized = false
    @State private var nextPicker: PadImportOptions.FolderRequest?
    @State private var partialFailure: String?
    @State private var retryRows: [MacImage] = []
    @ScaledMetric(relativeTo: .body) private var minimumTile: CGFloat = 152

    private var fromPhotos: Bool { session.picked.contains(where: PadPhotosImport.isStaged) }
    private var eligible: [MacImage] { session.rows.filter { !session.isExcluded($0.id) } }
    private var selected: [MacImage] { eligible.filter { !omitted.contains($0.id) } }
    private var busy: Bool { session.progress != nil }
    private var source: String {
        if fromPhotos { return L("Photos", as: "import source") }
        if session.picked.count == 1, let folder = session.picked.first, folder.hasDirectoryPath { return folder.lastPathComponent }
        return L("Files")
    }

    private var countText: String {
        session.files.count == 1 ? L("1 photo") : L("\(session.files.count.formatted()) photos", as: "import count")
    }

    var body: some View {
        NavigationStack {
            Group {
                if session.rows.isEmpty {
                    if session.scanning || session.readingHeaders || session.picked.isEmpty {
                        ProgressView()
                    } else { Text(L("No pictures were found.")).foregroundStyle(.secondary) }
                } else { grid }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { AuroraBackground().ignoresSafeArea() }
            .safeAreaInset(edge: .bottom, spacing: 0) { actions }
            .padIOTitle(L("Import Images"), subtitle: source + Fmt.dot + countText)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel"), action: cancel).disabled(busy).accessibilityIdentifier("pad.import.cancel")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(L("Options")) { options = true }.disabled(busy).accessibilityIdentifier("pad.import.options")
                    Menu {
                        Button(L("Select All")) { omitted.subtract(eligible.map(\.id)) }
                        Button(L("Select None")) { omitted.formUnion(eligible.map(\.id)) }
                    } label: { Label(L("More"), systemImage: "ellipsis") }
                    .disabled(busy || eligible.isEmpty)
                    .accessibilityIdentifier("pad.import.selection")
                }
            }
        }
        .appColorScheme()
        .onAppear {
            if !initialized {
                session.newCatalogName = L("Still catalog")
                initialized = true
            }
        }
        .onChange(of: session.picked) { _, picks in
            omitted.formIntersection(Set(session.rows.map(\.id)))
            if picks.contains(where: PadPhotosImport.isStaged) { session.placement = .intoLibrary }
        }
        .sheet(isPresented: $options, onDismiss: {
            if let nextPicker { self.nextPicker = nil; choose(nextPicker) }
        }) {
            PadImportOptions(session: session, fromPhotos: fromPhotos) { request in
                nextPicker = request
                options = false
            }
            .presentationDetents([.medium, .large], selection: $optionsDetent)
            .presentationDragIndicator(.visible)
            .appColorScheme()
        }
        .alert(L("Import Images"), isPresented: Binding(get: { partialFailure != nil }, set: { if !$0 { partialFailure = nil } })) {
            if !retryRows.isEmpty { Button(L("Retry")) { confirm(retryRows) } }
            Button(L("Done"), action: done)
        } message: { Text(partialFailure ?? "") }
    }

    private var grid: some View {
        GeometryReader { geo in
            let gap: CGFloat = 12
            let width = max(1, geo.size.width - 40)
            let count = max(1, Int((width + gap) / (minimumTile + gap)))
            let side = max(1, floor((width - CGFloat(count - 1) * gap) / CGFloat(count)))
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: count), spacing: 16) {
                    ForEach(session.rows) { image in
                        let excluded = session.isExcluded(image.id)
                        let duplicate = session.file(image.id).map(session.isDuplicate) == true
                        let checked = !excluded && !omitted.contains(image.id)
                        Button {
                            if checked { omitted.insert(image.id) } else { omitted.remove(image.id) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PadPhotoTile(image: image, side: side, selected: nil)
                                    .opacity(duplicate ? 0.5 : 1)
                                    .overlay(alignment: .bottomTrailing) {
                                        if checked {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.title2.weight(.semibold)).symbolRenderingMode(.palette)
                                                .foregroundStyle(Theme.onAccent, Theme.accentFill)
                                                .background(Circle().fill(.white).padding(2))
                                                .padding(6).accessibilityHidden(true)
                                        }
                                    }
                                Text(image.fileName).font(.subheadline).lineLimit(1).truncationMode(.middle)
                                if duplicate { Text(L("Already Imported")).font(.caption).foregroundStyle(.secondary) }
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(excluded || busy)
                        .accessibilityLabel(image.fileName).accessibilityValue(duplicate ? L("Already Imported") : "")
                        .accessibilityAddTraits(checked ? .isSelected : []).accessibilityIdentifier("pad.import.cell")
                    }
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if let p = session.progress {
                ProgressView(value: Double(p.done), total: Double(max(1, p.total))) {
                    Text(L("Importing \(p.done.formatted()) / \(p.total.formatted())")).font(.subheadline.monospacedDigit())
                }
                Button(L("Stop")) { session.stopAsked = true }
                    .padSettingsSecondary().disabled(session.stopAsked).accessibilityIdentifier("pad.import.stop")
            } else {
                if !session.scanning, !session.readingHeaders, !session.picked.isEmpty, let reason = issue {
                    Text(reason).font(.footnote).foregroundStyle(.secondary)
                }
                let chosen = selected
                let targets = chosen.isEmpty ? eligible : chosen
                Button {
                    confirm(targets)
                } label: {
                    Text(importTitle(selected: chosen.count, available: targets.count))
                        .frame(maxWidth: .infinity)
                }
                .padSettingsPrimary().controlSize(.large)
                .disabled(!session.canImport || session.loadingExisting || targets.isEmpty)
                .accessibilityIdentifier("mac.import.go")
            }
        }
        // One action, not a bar across the whole landscape screen: the width of a sheet's button, centred.
        .frame(maxWidth: 440).frame(maxWidth: .infinity)
        .padding(.horizontal, 20).padding(.vertical, 10)
    }

    private func importTitle(selected: Int, available: Int) -> String {
        switch selected {
        case 0: L("Import All (\(available.formatted()))")
        case 1: L("Import 1 photo")
        default: L("Import \(selected.formatted()) photos")
        }
    }

    private var issue: String? {
        if session.placement == .copyToFolder, let folder = session.copyFolder, !MacCatalogActions.isInDocuments(folder) {
            return L("Choose a folder in On My iPad › Still.")
        }
        if session.destination == .newCatalog, !MacCatalogActions.isInDocuments(session.newCatalogFolder) {
            return L("Choose a folder in On My iPad › Still.")
        }
        return (session.problem ?? session.notReady).map { L(shown: $0) }
    }

    private func confirm(_ images: [MacImage]) {
        guard session.canImport, !images.isEmpty else { return }
        Task {
            guard let result = await session.run(images) else { return }
            if result.failed.isEmpty { done(); return }
            let failures = result.failed.sorted { $0.key < $1.key }
            let names = failures.prefix(3).map { URL(fileURLWithPath: $0.key).lastPathComponent + " — " + L(shown: $0.value) }
            let paths = Set(failures.map { URL(fileURLWithPath: $0.key).standardizedFileURL.path })
            let identified = images.filter { paths.contains($0.url.standardizedFileURL.path) }
            retryRows = identified.count == failures.count ? identified : []
            let summary = names.joined(separator: "\n") + (failures.count > names.count ? "\n… +\(failures.count - names.count)" : "")
            partialFailure = L("Skipped: \(summary).")
        }
    }
}

extension View {
    @ViewBuilder func padIOTitle(_ title: String, subtitle: String) -> some View {
        if #available(iOS 26, *) {
            navigationTitle(title).navigationSubtitle(Text(subtitle)).navigationBarTitleDisplayMode(.inline)
        } else {
            navigationTitle(title).navigationBarTitleDisplayMode(.inline).toolbar {
                ToolbarItem(placement: .principal) {
                    VStack { Text(title).font(.headline); Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }
}
#endif
