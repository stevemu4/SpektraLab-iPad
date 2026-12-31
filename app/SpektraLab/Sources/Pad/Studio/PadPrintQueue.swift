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

struct StudioMissingPrint {
    let item: StudioPrint
    let indices: Set<Int>
    let names: [String]
    var detail:String {
        let list = names.prefix(3).joined(separator:"、") + (names.count > 3 ? "等" : "")
        return "无法读取\(list)，共 \(indices.count) 张。可按原顺序装订其余 \(item.frames.count-indices.count) 张，作品草稿不变。也可以保留进度，找回原片后再试。"
    }
}

struct StudioPrintPrompts: ViewModifier {
    @Bindable var lab: PadStudioStore
    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge:.bottom) {
                if lab.freezing && !lab.pauseAfterSnapshot {
                    Button("先停在这里") { lab.pausePrint() }
                        .buttonStyle(.bordered).padding(.bottom)
                        .accessibilityIdentifier("still.studio.pausePrint")
                }
            }
            .alert("暂停或取消定影？",isPresented:$lab.confirmStop) {
                Button("继续定影",role:.cancel){}
                Button("先停在这里") { lab.pausePrint() }
                Button("取消并删除",role:.destructive){ lab.stopAndDiscardPrint() }
            } message: { Text("暂停会保留进度，之后可在「我的作品」接着做。取消并删除只会移除本次未完成的版本。") }
            .alert("上次定影未完成",isPresented:Binding(get:{ lab.pendingPrint != nil },
                    set:{ if !$0 { lab.pendingPrint = nil } }),presenting:lab.pendingPrint) { item in
                Button("接着做") { lab.freeze(resuming:item) }
                Button("稍后",role:.cancel){}
                Button("删除进度…",role:.destructive){ lab.printToDelete = item.edition.id }
            } message: { item in
                Text(lab.pendingCount == 0 ? "\(item.edition.book.name) 第 \(item.edition.index) 版还差装订。" :
                     "\(item.edition.book.name) 第 \(item.edition.index) 版还差 \(lab.pendingCount) 张，将按开始时的调整继续定影。")
            }
            .alert("删除这次定影进度？",isPresented:Binding(get:{ lab.printToDelete != nil },
                    set:{ if !$0 { lab.printToDelete = nil } }),presenting:lab.printToDelete) { id in
                Button("保留",role:.cancel){}
                Button("删除进度",role:.destructive) { lab.removePrint(id,completed:false) }
            } message: { _ in Text("本次已定影的照片将一同删除。原片、草稿和已完成的版本不受影响。") }
            .alert("部分原片无法读取",isPresented:Binding(get:{ lab.missingPrint != nil },
                    set:{ if !$0 { lab.missingPrint = nil } }),presenting:lab.missingPrint) { missing in
                Button("保留进度",role:.cancel){}
                Button("去掉缺片，其余装订") { lab.freeze(resuming:missing.item,omitting:missing.indices) }
            } message: { missing in Text(missing.detail) }
    }
}

extension PadStudioStore {
    var printArchive: StudioPrintArchive { StudioPrintArchive(root:root) }

    func loadPrintIndex() {
        do {
            let loaded = try printArchive.load()
            record = loaded.record
            error = loaded.warning
        } catch {
            readOnly = true
            self.error = "无法打开作品索引，已保留原文件，本次仅可预览。"
        }
    }

    func printJobs() -> [StudioPrintArchive.Job] {
        do { return try printArchive.jobs(excluding:record.versions) }
        catch { self.error = "无法读取定影任务，请检查储存空间和文件权限。"; return [] }
    }

    func findUnfinishedPrint() {
        guard !readOnly, processing == nil, pendingPrint == nil, error == nil, missingPrint == nil,
              route == .story || route == .fixed || route == .roll else { return }
        let jobs = printJobs()
        if route != .roll, let job = jobs.first(where:{ $0.item?.edition.book.id == book.id }) {
            pendingCount = job.remaining
            pendingPrint = job.item
        } else if !jobs.isEmpty {
            message("有 \(jobs.count) 个未完成的定影，可在「我的作品」查看")
        }
    }

    func openPrintBook(_ snapshot:StudioBook) {
        if let i = record.books.firstIndex(where:{ $0.id == snapshot.id }) {
            record.active = i
        } else {
            // Index recovery cannot recreate the user's working draft. Keep a
            // separate copy of the archived order, never replace another book.
            var recovered = snapshot
            recovered.applied = nil
            record.books.append(recovered)
            record.active = record.books.count-1
        }
        focusKey = book.order.first ?? ""
        proof = nil
    }

    @discardableResult func removePrint(_ id:UUID, completed:Bool) -> Bool {
        guard !readOnly, processing == nil else { return false }
        do {
            if completed {
                guard let i = record.versions.firstIndex(where:{ $0.id == id }) else { return false }
                let version = record.versions.remove(at:i)
                // Publish first: a crash before unlink is recoverable from Edition.json.
                guard persist() else { record.versions.insert(version,at:i); return false }
                do { try printArchive.deleteVersion(version) }
                catch {
                    record.versions.insert(version,at:i)
                    if !persist() { return false }
                    throw error
                }
                if selectedEdition == id {
                    selectedEdition = nil
                    if route == .fixed { route = book.order.isEmpty ? .roll : .story }
                }
            } else {
                try printArchive.deletePending(id,excluding:record.versions)
                if pendingPrint?.edition.id == id { pendingPrint = nil }
                if missingPrint?.item.edition.id == id { missingPrint = nil }
            }
            return true
        } catch {
            self.error = "未能删除，请检查版本目录和文件权限。\n" + error.localizedDescription
            return false
        }
    }

    func pausePrint() {
        guard freezing else { return }
        if printReady { worker?.cancel() }
        else {
            // Before the atomic snapshot rename there is nothing to resume.
            pauseAfterSnapshot = true
            processing = "正在保存定影进度"
        }
    }

    func stopAndDiscardPrint() {
        guard freezing else { return }
        discardOnStop = true
        worker?.cancel()
    }

    private func snapshot(_ edition: StudioVersion) async throws -> StudioPrint {
        var item = StudioPrint(edition:edition,frames:[])
        let fm = FileManager.default, folder = directory(edition)
        let staging = root.appendingPathComponent(".stage-" + edition.id.uuidString)
        try fm.createDirectory(at:staging,withIntermediateDirectories:false)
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
            guard try fm.attributesOfItem(atPath:source.path)[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try fm.copyItem(at:source,to:url)
            item.assets[name] = try EditArchive.digest(url)
        }
        for frame in item.frames {
            try Task.checkCancellation()
            for asset in FoundMaskKeeping.assets(frame.edit) {
                guard FoundMaskFiles.isAsset(asset), let url = await FoundMaskFiles.shared.url(asset,in:frame.id) else {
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

    func freeze(resuming prior: StudioPrint? = nil, omitting omitted:Set<Int> = []) {
        guard !readOnly, processing == nil else { return }
        guard !model.exporter.isExporting else { error = "正在导出照片，请等导出结束后再定影。"; return }
        if let prior {
            guard !record.versions.contains(where:{ $0.id == prior.edition.id }) else { return }
        } else {
            guard !book.order.isEmpty else { return }
            findUnfinishedPrint()
            if pendingPrint != nil || error != nil { return }
        }
        var edition = prior?.edition ?? StudioVersion(book:book,index:(editions.map(\.index).max() ?? 0)+1,
            files:[],looks:[],build:Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "22")
        if prior == nil { edition.engine = model.darkroom.commit }
        let folder = directory(edition)
        freezing = true
        printReady = prior != nil
        processing = "正在核对原片"
        worker = Task {
            let activity = PadActivity.shared
            let token = activity.begin()
            defer {
                activity.end(token)
                processing = nil; freezing = false; confirmStop = false; worker = nil
                discardOnStop = false; pauseAfterSnapshot = false; printReady = false
            }
            do {
                let item: StudioPrint
                if let prior {
                    item = try printArchive.pending(prior.edition.id)
                    guard item.frames.map(\.id) == prior.frames.map(\.id),
                          item.edition.book.order == prior.edition.book.order,
                          item.edition.book.id == prior.edition.book.id else { throw CocoaError(.fileReadCorruptFile) }
                    try EditArchive.recoverAssets(folder,to:ImportService.root,receipt:.init(date:Date(),hashes:item.assets))
                    if item.marks.contains(where:{ model.watermarks.mark($0.id) == nil }) { model.watermarks.load() }
                } else {
                    try printArchive.prepare()
                    item = try await snapshot(edition)
                    printReady = true
                    if pauseAfterSnapshot { throw CancellationError() }
                }
                edition = item.edition
                edition.sizes = []
                edition.files = []
                edition.book.order = []
                edition.looks = []
                var missing = Set<Int>()
                var names = [String]()
                let recipe = ExportRecipe(format:.jpeg,size:.full,colour:.sRGB,destination:.files)
                for (i,frame) in item.frames.enumerated() {
                    try await activity.ready()
                    let name = StudioPrint.name(i), dest = folder.appendingPathComponent(name)
                    let key = item.edition.book.order[i]
                    processing = "定影  \(i+1) / \(item.frames.count)"
                    if StudioPrint.dimensions(dest) == nil {
                        if omitted.contains(i) { missing.insert(i); names.append(record.names[key] ?? name); continue }
                        let original: LibraryFrame?
                        if let f = model.library.frame(frame.id) { original = f } else { original = await resolve(key) }
                        guard let original, original.id == frame.id, original.original.isAvailable,
                              !original.isComposite, !model.exporter.exportsPreview(original) else {
                            missing.insert(i); names.append(record.names[key] ?? name)
                            continue
                        }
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
                    edition.book.order.append(key)
                    edition.looks.append(item.edition.looks[i])
                }
                try await activity.ready()
                guard !edition.files.isEmpty else { throw StudioIssue.reason("没有可装订的照片，请找回原片后再试。") }
                guard missing.isSubset(of:omitted) else {
                    missingPrint = StudioMissingPrint(item:item,indices:missing,names:names)
                    return
                }
                let files = edition.files.map { folder.appendingPathComponent($0) }
                // A previously interrupted binding may have the same page count
                // but a different subset of originals. Rebuild both derivatives.
                try StudioArchive.contact(files,in:folder)
                processing = "正在装订画册"
                let layout = edition.book
                // Never let Core Graphics truncate an existing PDF in place.
                let oldPDF = folder.appendingPathComponent("Still.pdf")
                if FileManager.default.fileExists(atPath:oldPDF.path) {
                    try FileManager.default.removeItem(at:oldPDF)
                }
                try await activity.foreground {
                    let pdf = Task.detached(priority:.userInitiated) { try StudioArchive.album(files,book:layout,in:folder) }
                    try await withTaskCancellationHandler { try await pdf.value } onCancel: { pdf.cancel() }
                    try Task.checkCancellation()
                }
                try await activity.ready()
                try JSONEncoder().encode(edition).write(to:folder.appendingPathComponent("Edition.json"),options:.atomic)
                record.versions.append(edition)
                guard persist() else {
                    record.versions.removeLast()
                    try? FileManager.default.removeItem(at:folder.appendingPathComponent("Edition.json"))
                    return
                }
                try? FileManager.default.removeItem(at:folder.appendingPathComponent("Pending"))
                openPrintBook(edition.book)
                selectedEdition = edition.id; route = .fixed
            } catch {
                if Task.isCancelled || (pauseAfterSnapshot && printReady) {
                    if discardOnStop {
                        do {
                            if printReady { try printArchive.deletePending(edition.id,excluding:record.versions) }
                            message("已取消定影，原有版本不变")
                        } catch { self.error = "未能删除定影进度，请在「我的作品」中检查。" }
                    } else if printReady {
                        message("定影已暂停，可在「我的作品」接着做")
                    }
                } else {
                    self.error = (printReady ? "定影进度已保留，请在「我的作品」中检查。\n" : "未生成新版本。\n") + error.localizedDescription
                }
            }
        }
    }
}
#endif
