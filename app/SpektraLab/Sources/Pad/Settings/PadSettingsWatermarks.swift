#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import UniformTypeIdentifiers

struct PadSettingsWatermarks: View {
    @Environment(AppServices.self) private var model
    @ScaledMetric(relativeTo: .body) private var thumbnail: CGFloat = 48
    @State private var picking = false
    @State private var importing = false
    @State private var note: String?
    @State private var editing: WatermarkMark?
    @State private var name = ""
    @State private var removing: WatermarkMark?

    private var store: WatermarkStore { model.watermarks }

    var body: some View {
        Form { rows }
            .dropDestination(for: URL.self) { urls, _ in
                guard !importing, !urls.isEmpty else { return false }
                Task { await add(urls) }
                return true
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.png], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): Task { await add(urls) }
                case .failure(let error):
                    if (error as NSError).code != NSUserCancelledError { note = L("The picture could not be read.") }
                }
            }
            .alert(L("Rename Watermark"), isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
                   presenting: editing) { mark in
                TextField(L("Name"), text: $name)
                Button(L("Rename")) { store.rename(mark.id, to: name) }
                Button(L("Cancel"), role: .cancel) {}
            }
            .confirmationDialog(L("Delete…"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { mark in
                Button(L("Delete"), role: .destructive) { store.delete(mark.id) }
                Button(L("Cancel"), role: .cancel) {}
            } message: { mark in
                Text(MacSettingsWatermarks.deleteMessage(uses: store.usage(of: mark.id)))
            }
    }

    @ViewBuilder private var rows: some View {
        Section {
            if store.marks.isEmpty { Text(L("No watermarks yet")).foregroundStyle(.secondary) }
            ForEach(store.marks) { mark in
                LabeledContent {
                    Menu {
                        Button(L("Rename…")) { name = mark.name; editing = mark }
                        Button(L("Delete…"), role: .destructive) { removing = mark }
                    } label: { Label(L("Watermark actions"), systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
                } label: {
                    HStack {
                        WatermarkThumbnail(mark: mark.id, cell: 6)
                            .frame(width: thumbnail, height: thumbnail).clipShape(.rect(cornerRadius: 8))
                        VStack(alignment: .leading) {
                            Text(verbatim: mark.name)
                            Text(verbatim: "\(mark.w) × \(mark.h) px").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button(L("Add Watermark")) { picking = true }
                .padSettingsPrimary().disabled(importing)
            if let note { Text(note).font(.footnote).accessibilityIdentifier("pad.settings.watermarks.result") }
        } header: {
            Text(L("Your watermarks"))
        } footer: {
            Text(L("Only a PNG with a transparent background.")).font(.footnote)
        }
    }

    private func add(_ urls: [URL]) async {
        guard !importing else { return }
        importing = true
        defer { importing = false }
        var messages: [String] = []
        for url in urls {
            switch await store.add(fileAt: url) {
            case .success(.new): break
            case .success(.existing(let mark)): messages.append(L("“\(mark.name)” is already in your watermarks."))
            case .failure(let refusal): messages.append(url.lastPathComponent + "\n" + refusal.message)
            }
        }
        note = messages.isEmpty ? nil : messages.joined(separator: "\n")
    }
}
#endif
