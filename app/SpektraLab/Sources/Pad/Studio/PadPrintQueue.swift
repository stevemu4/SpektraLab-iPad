#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import ImageIO

/// Edits.json is immutable. Numbered JPEGs become checkpoints only through a
/// same-directory rename. A kill between the rename and the next step is safe.
struct StudioPrint: Codable {
    struct Frame: Codable {
        let id: UUID
        let edit: FrameEdit
    }
    var edition: StudioVersion
    var frames: [Frame]
    var assets: [String:String] = [:]
    var marks: [WatermarkMark] = []
    static func name(_ index:Int) -> String { String(format:"%03d.jpg",index+1) }
    static func dimensions(_ url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let info = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, StudioArchive.thumbnail(url,edge:64) != nil else { return nil }
        return "\(w)×\(h)"
    }
}

struct StudioPrintPrompts: ViewModifier {
    @Bindable var lab: PadStudioStore
    func body(content: Content) -> some View {
        content
            .alert("取消定影并删除这次进度？",isPresented:$lab.confirmStop) {
                Button("继续定影",role:.cancel){}
                Button("取消并删除",role:.destructive){ lab.worker?.cancel() }
            } message: { Text("只会删除本次未完成的版本。原片和已定影的版本都会保留。") }
            .alert("上次定影未完成",isPresented:Binding(get:{ lab.pendingPrint != nil },
                    set:{ if !$0 { lab.pendingPrint = nil } }),presenting:lab.pendingPrint) { item in
                Button("接着做") { lab.freeze(resuming:item) }
                Button("稍后",role:.cancel){}
                Button("删掉",role:.destructive){ lab.discardPrint(item.edition) }
            } message: { item in
                Text(lab.pendingCount == 0 ? "第 \(item.edition.index) 版还差装订。" :
                     "第 \(item.edition.index) 版还差 \(lab.pendingCount) 张，将按开始时的调整继续定影。")
            }
    }
}

extension PadStudioStore {
    func findUnfinishedPrint() {
        guard !readOnly, !freezing, pendingPrint == nil, route == .story || route == .fixed else { return }
        let folders = (try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil,
                                                                   options:.skipsHiddenFiles)) ?? []
        for dir in folders where FileManager.default.fileExists(atPath:dir.appendingPathComponent("Pending").path) {
            guard let id = UUID(uuidString:dir.lastPathComponent), !record.versions.contains(where:{$0.id == id}) else { continue }
            do {
                let item = try JSONDecoder().decode(StudioPrint.self,from:Data(contentsOf:dir.appendingPathComponent("Edits.json")))
                let order = item.edition.book.order
                guard item.edition.id == id, order.count == item.frames.count, !order.isEmpty,
                      Set(order).count == order.count else { throw CocoaError(.fileReadCorruptFile) }
                guard item.edition.book.id == book.id else { continue }
                pendingCount = item.frames.indices.filter {
                    !FileManager.default.fileExists(atPath:dir.appendingPathComponent(StudioPrint.name($0)).path)
                }.count
                pendingPrint = item
                return
            } catch {
                self.error = "未完成版本的编辑快照无法读取，文件已保留。"
                return
            }
        }
    }

    func discardPrint(_ edition: StudioVersion) {
        guard !record.versions.contains(where:{$0.id == edition.id}) else { return }
        do { try FileManager.default.removeItem(at:directory(edition)) }
        catch { self.error = "未能删除定影进度。\n" + error.localizedDescription }
    }

    private func snapshot(_ edition: StudioVersion) async throws -> StudioPrint {
        var item = StudioPrint(edition:edition,frames:[])
        let fm = FileManager.default, folder = directory(edition)
        let staging = root.appendingPathComponent(".stage-" + edition.id.uuidString)
        try fm.createDirectory(at:staging,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:staging) }
        for key in edition.book.order {
            try await PadActivity.shared.ready()
            guard let f = await resolve(key), f.original.isAvailable, !f.isComposite, !model.exporter.exportsPreview(f) else {
                throw StudioIssue.unavailable(record.names[key] ?? "照片")
            }
            let edit = model.openSession(f.id)?.edit ?? f.edit
            item.frames.append(.init(id:f.id,edit:edit))
            item.edition.looks.append(edit.appliesFilm ? StudioLook(edit.params) : nil)
        }
        func keep(_ source: URL,_ name: String) throws {
            let url = staging.appendingPathComponent(name)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try fm.copyItem(at:source,to:url)
            item.assets[name] = try EditArchive.digest(url)
        }
        for frame in item.frames {
            try Task.checkCancellation()
            for asset in FoundMaskKeeping.assets(frame.edit) {
                guard let url = await FoundMaskFiles.shared.url(asset,in:frame.id) else {
                    throw StudioIssue.reason("照片的蒙版已丢失，请先检查图层。")
                }
                let name = "Masks/" + frame.id.uuidString + "/" + FoundMaskFiles.fileName(asset)
                if item.assets[name] == nil { try keep(url,name) }
            }
            for mark in frame.edit.watermarks.map(\.mark) where !item.marks.contains(where:{ $0.id == mark }) {
                guard let info = model.watermarks.mark(mark) else { throw StudioIssue.reason("照片的水印已丢失，请先检查水印。") }
                item.marks.append(info)
                try keep(model.watermarks.fileURL(mark),"Watermarks/"+mark.uuidString+".png")
            }
        }
        try JSONEncoder().encode(item).write(to:staging.appendingPathComponent("Edits.json"),options:.atomic)
        try Data().write(to:staging.appendingPathComponent("Pending"),options:.atomic)
        try Task.checkCancellation()
        try fm.moveItem(at:staging,to:folder)
        return item
    }

    func freeze(resuming prior: StudioPrint? = nil) {
        guard !readOnly, processing == nil, !model.exporter.isExporting,
              prior != nil || !book.order.isEmpty else { return }
        if prior == nil { findUnfinishedPrint(); if pendingPrint != nil || error != nil { return } }
        var edition = prior?.edition ?? StudioVersion(book:book,index:(editions.map(\.index).max() ?? 0)+1,
            files:[],looks:[],build:Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "22")
        if prior == nil { edition.engine = model.darkroom.commit }
        let folder = directory(edition)
        freezing = true
        processing = "正在核对原片"
        worker = Task {
            let activity = PadActivity.shared
            let token = activity.begin()
            defer {
                activity.end(token)
                processing = nil; freezing = false; confirmStop = false; worker = nil
            }
            do {
                let item: StudioPrint
                if let prior {
                    item = prior
                    for (name,hash) in item.assets {
                        guard EditArchive.allowed(name), try EditArchive.digest(folder.appendingPathComponent(name)) == hash
                        else { throw CocoaError(.fileReadCorruptFile) }
                    }
                    try EditArchive.recoverAssets(folder,to:ImportService.root,receipt:.init(date:Date(),hashes:item.assets))
                    if item.marks.contains(where:{ model.watermarks.mark($0.id) == nil }) { model.watermarks.load() }
                } else { item = try await snapshot(edition) }
                edition = item.edition
                edition.sizes = []
                let recipe = ExportRecipe(format:.jpeg,size:.full,colour:.sRGB,destination:.files)
                for (i,frame) in item.frames.enumerated() {
                    try await activity.ready()
                    let name = StudioPrint.name(i), dest = folder.appendingPathComponent(name)
                    processing = "定影  \(i+1) / \(item.frames.count)"
                    if StudioPrint.dimensions(dest) == nil {
                        let key = item.edition.book.order[i]
                        let original: LibraryFrame?
                        if let f = model.library.frame(frame.id) { original = f } else { original = await resolve(key) }
                        guard let original, original.id == frame.id, original.original.isAvailable,
                              !model.exporter.exportsPreview(original) else { throw StudioIssue.unavailable(record.names[key] ?? name) }
                        try await activity.foreground { [model] in
                            try await model.exporter.withRenderedPhoto(frame.id,recipe:recipe,snapshot:frame.edit) { source in
                                let part = folder.appendingPathComponent(".printing.jpg")
                                let fm = FileManager.default
                                if fm.fileExists(atPath:part.path) { try fm.removeItem(at:part) }
                                defer { try? fm.removeItem(at:part) }
                                try fm.copyItem(at:source,to:part)
                                guard StudioPrint.dimensions(part) != nil else { throw CocoaError(.fileReadCorruptFile) }
                                try Task.checkCancellation()
                                guard rename(part.path,dest.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
                            }
                        }
                    }
                    guard let size = StudioPrint.dimensions(dest) else { throw CocoaError(.fileReadCorruptFile) }
                    edition.sizes?.append(size)
                    edition.files.append(name)
                }
                try await activity.ready()
                let files = edition.files.map { folder.appendingPathComponent($0) }
                if StudioPrint.dimensions(folder.appendingPathComponent("Contact.jpg")) == nil {
                    try StudioArchive.contact(files,in:folder)
                }
                processing = "正在装订画册"
                let layout = edition.book
                try await activity.foreground {
                    if let existing = CGPDFDocument(folder.appendingPathComponent("Still.pdf") as CFURL),
                       existing.numberOfPages == StudioSpread.pages(layout).count { return }
                    let pdf = Task.detached(priority:.userInitiated) { try StudioArchive.album(files,book:layout,in:folder) }
                    try await withTaskCancellationHandler { try await pdf.value } onCancel: { pdf.cancel() }
                    try Task.checkCancellation()
                }
                try await activity.ready()
                try JSONEncoder().encode(edition).write(to:folder.appendingPathComponent("Edition.json"),options:.atomic)
                record.versions.append(edition)
                guard persist() else { record.versions.removeLast(); return }
                try? FileManager.default.removeItem(at:folder.appendingPathComponent("Pending"))
                selectedEdition = edition.id; route = .fixed
            } catch {
                if Task.isCancelled {
                    if FileManager.default.fileExists(atPath:folder.path) { discardPrint(edition) }
                    message("已取消定影，原有版本不变")
                } else {
                    let kept = FileManager.default.fileExists(atPath:folder.path)
                    self.error = (kept ? "定影进度已保留，回到作品可继续。\n" : "未生成新版本。\n") + error.localizedDescription
                }
            }
        }
    }
}
#endif
