import SwiftUI

struct LibrarySaveWarning: View {
    let model: AppServices
    var body: some View {
        if model.library.recoveryFailed {
            Label(L("Library recovery failed. Check available space and reopen Still."),systemImage:"exclamationmark.triangle.fill")
                .padding(10).foregroundStyle(.black).background(.yellow)
        } else if let message = model.library.saveFailure {
            HStack {
                Image(systemName:"exclamationmark.triangle.fill")
                VStack(alignment:.leading,spacing:3) {
                    Text(L("Edits not saved. Check available space and retry.")).font(.headline)
                    Text(message).font(.caption).lineLimit(2)
                }
                Spacer()
                Button(L("Retry")) { model.library.flush() }.buttonStyle(.bordered)
            }
            .padding(10).foregroundStyle(.black).background(.yellow)
            .accessibilityIdentifier("still.library.writeFailure")
        } else if let message = model.library.backupFailure {
            HStack {
                Label(L("Edits saved. Daily backup failed."),systemImage:"exclamationmark.triangle.fill")
                Text(message).font(.caption).lineLimit(2)
                Button(L("Retry")) { model.library.flush() }.buttonStyle(.bordered)
            }
            .padding(10).foregroundStyle(.black).background(.yellow)
            .accessibilityIdentifier("still.library.backupFailure")
        }
    }
}

struct EditRecovery: View {
    let model: AppServices
    @State private var choices: [EditArchive.Summary] = []
    @State private var scanning = true
    @State private var refresh = 0
    @State private var shown = false
    @State private var selected: URL?
    @State private var message: String?
    var body: some View {
        Button {
            scanning = true
            shown = true
        } label: { Label(L("Restore edit backup"),systemImage:"clock.arrow.circlepath") }
        .disabled(model.library.persistence == nil || model.library.recoveryFailed || model.exporter.isExporting)
        .accessibilityIdentifier("still.library.restore")
        .sheet(isPresented:$shown) {
            NavigationStack {
                List {
                    Text(L("Only edits of matching photos are restored. New photos stay. A safety copy is made first."))
                        .font(.subheadline).foregroundStyle(.secondary)
                    if scanning { ProgressView() } else if choices.isEmpty { Text(L("No edit backups yet")) }
                    ForEach(choices,id:\.url) { choice in
                        Button {
                            selected = choice.url
                        } label: {
                            VStack(alignment:.leading) {
                                Text(choice.date.formatted(date:.abbreviated,time:.standard))
                                HStack {
                                    Text(choice.url.lastPathComponent.contains("-before-") ? L("Before restore") : L("Before the first save of the day"))
                                    if let count = choice.count { Text(L("\(count) frames")) }
                                }.font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .task(id:refresh) {
                    guard let root = model.library.persistence?.url.deletingLastPathComponent() else { return }
                    scanning = true; choices = []
                    let verified = await Task.detached(priority:.utility) { EditArchive.summaries(root) }.value
                    if !Task.isCancelled { choices = verified; scanning = false }
                }
                .navigationTitle(L("Restore edit backup"))
                .toolbar { Button(L("Close")) { shown = false } }
                .alert(L("Restore edit backup"),isPresented:Binding(get:{selected != nil},set:{if !$0 {selected = nil}})) {
                    Button(L("Cancel"),role:.cancel){}
                    Button(L("Restore edits")) { if let url = selected { restore(url) } }
                } message: { Text(L("Only edits of matching photos are restored. New photos stay. A safety copy is made first.")) }
                .alert(L("Restore edit backup"),isPresented:Binding(get:{message != nil},set:{ if !$0 { message = nil }})) {
                    Button(L("OK"),role:.cancel){}
                } message: { Text(message ?? "") }
            }
        }
    }
    private func restore(_ url: URL) {
        let catalog = model.library
        guard let p = catalog.persistence, !model.exporter.isExporting else { return }
        let root = p.url.deletingLastPathComponent()
        defer { refresh += 1 }
        do {
            let receipt = try EditArchive.validate(url)
            let saved = LibraryPersistence(url:url.appendingPathComponent(LibraryPersistence.fileName))
            guard let source = saved.load(), saved.canRestore, p.canRestore else { throw CocoaError(.fileReadCorruptFile) }
            let matching = source.frames.filter { catalog.frame($0.id) != nil }
            guard !matching.isEmpty else { message = L("No matching photos"); return }
            guard catalog.flush() else { message = catalog.saveFailure; return }
            try p.backupForRestore(preserving:url)
            try EditArchive.recoverAssets(url,to:root,receipt:receipt)
            if receipt.hashes.keys.contains(where:{$0.hasPrefix("Watermarks/")}) { model.watermarks.load() }
            catalog.batch {
                for f in matching where catalog.frame(f.id)?.edit != f.edit {
                    model.change(f.id,as:.develop,.adjustment) { $0 = f.edit }
                }
            }
            message = catalog.flush() ? L("Edits restored") : catalog.saveFailure
        } catch { message = error.localizedDescription }
    }
}
