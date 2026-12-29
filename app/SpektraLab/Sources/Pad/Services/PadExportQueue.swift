#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation
import SwiftUI
import Photos

/// One journal per library. A row is reserved with an output name and digest
/// *before* moving it, so a kill just after the move won't create another copy.
struct PadExportJournal: Codable {
    struct Row: Codable {
        enum Photo: String, Codable { case none, pending, saving, saved, outside, uncertain, missed }
        let id: UUID
        let name: String
        var output: String?
        var digest: String?
        var placed = false
        var photo: Photo
        var finished: Bool { placed && photo != .pending && photo != .saving }
    }
    let id: UUID
    let recipe: ExportRecipe
    var bookmark: Data?
    var rows: [Row]
    var remaining: Int { rows.filter { !$0.finished }.count }
    var share: Bool { recipe.destination == .share }
    var shareDir: URL { ImportService.root.appendingPathComponent("Share-" + id.uuidString,isDirectory:true) }
    var ticket: URL { ImportService.root.appendingPathComponent("Photos-" + id.uuidString) }
    static var url: URL { ImportService.root.appendingPathComponent("ExportQueue.json") }
    func write() throws {
        try FileManager.default.createDirectory(at:ImportService.root,withIntermediateDirectories:true)
        try JSONEncoder().encode(self).write(to:Self.url,options:.atomic)
    }
    static func read() throws -> Self {
        let job = try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
        guard !job.rows.isEmpty, job.rows.allSatisfy({ row in
            [row.name,row.output ?? row.name].allSatisfy { !$0.isEmpty && !$0.contains("/") && $0 != "." && $0 != ".." }
        }) else { throw CocoaError(.fileReadCorruptFile) }
        return job
    }
    static func bookmark(_ folder: URL) throws -> Data {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        return try folder.bookmarkData()
    }
    func target() -> URL? {
        if share { return shareDir }
        var stale = false
        guard let bookmark, let url = try? URL(resolvingBookmarkData:bookmark,options:[],bookmarkDataIsStale:&stale),
              MacExportFolder.isReachable(url) else { return nil }
        return url
    }
    static func vacant(_ name: String, in folder: URL) throws -> String {
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        for n in 1...9999 {
            let item = n == 1 ? name : "\(stem)-\(n)" + (ext.isEmpty ? "" : "." + ext)
            if !FileManager.default.fileExists(atPath:folder.appendingPathComponent(item).path) { return item }
        }
        throw CocoaError(.fileWriteFileExists)
    }
    static func commit(_ part: URL, to url: URL) throws {
        guard renamex_np(part.path,url.path,UInt32(RENAME_EXCL)) != 0 else { return }
        guard errno == ENOTSUP || errno == EINVAL else { throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno)) }
        try FileManager.default.moveItem(at:part,to:url)
    }
}

@Observable @MainActor
final class PadExportQueue {
    typealias Job = PadExportJournal
    static let shared = PadExportQueue()
    var prompt = false
    var picking = false
    var pageShown = false
    var message: String?
    var sharing: [URL] = []
    private var loaded = false
    private var resuming = false
    private var job: Job?
    private var destination: URL?
    var remaining: Int { job?.remaining ?? 0 }
    var isShare: Bool { job?.share == true }
    var canBegin: Bool {
        if resuming { return true }
        if FileManager.default.fileExists(atPath:Job.url.path) {
            load()
            return false
        }
        return true
    }
    func onLaunch() {
        guard !loaded else { return }
        loaded = true
        // Private renders from a previous process have no checkpoint value.
        // Completed share items live under Application Support until dismissal.
        let fm = FileManager.default
        if let old = try? fm.contentsOfDirectory(at:ExportService.folder,includingPropertiesForKeys:nil) {
            for url in old where UUID(uuidString:url.lastPathComponent) != nil { try? fm.removeItem(at:url) }
        }
        if FileManager.default.fileExists(atPath:Job.url.path) { load() }
    }
    private func load() {
        do {
            let saved = try Job.read()
            job = saved
            if !saved.share && saved.remaining == 0 { finish(saved); return }
            prompt = true
        } catch { message = "无法读取导出进度，已导出的照片仍在原文件夹。\n" + error.localizedDescription }
    }

    func resume(_ model: AppServices, folder: URL? = nil) {
        guard let saved = job, !MacExportRun.shared.isRunning, !model.exporter.isExporting else { return }
        guard let folder = folder ?? saved.target() else { picking = true; return }
        guard saved.rows.allSatisfy({model.library.frame($0.id) != nil}) else {
            message = "有照片暂时无法读取。导出进度已保留，请重新连接原图库后再试。"
            return
        }
        resuming = true
        defer { resuming = false }
        let began = MacExportRun.shared.start(saved.rows.map(\.id),recipe:saved.recipe,
                                             folder:saved.share ? nil : folder,exporter:model.exporter)
        if !began && message == nil { message = "暂时无法继续，导出进度已保留。" }
    }

    func prepare(_ batch: ExportService.Batch,folder: URL?) -> Bool {
        do {
            let photos = !resuming && folder != nil && PadPhotoLibrary.exportsToPhotos
            var saved: Job
            if resuming, let job {
                saved = job
                guard saved.rows.map(\.id) == batch.items.map(\.id) else { throw CocoaError(.fileNoSuchFile) }
            } else {
                saved = Job(id:UUID(),recipe:batch.recipe,rows:batch.items.map {
                    .init(id:$0.id,name:$0.fileName,photo:photos ? .pending : .none)
                })
            }
            if let folder { saved.bookmark = try Job.bookmark(folder) }
            if saved.share {
                try FileManager.default.createDirectory(at:saved.shareDir,withIntermediateDirectories:true)
            }
            try saved.write()
            destination = folder ?? saved.shareDir
            job = saved
            return true
        } catch { message = "未能保存导出进度。\n" + error.localizedDescription; return false }
    }

    func discard() {
        do {
            if let job {
                try? FileManager.default.removeItem(at:job.ticket)
                if job.share { try? FileManager.default.removeItem(at:job.shareDir) }
            }
            if FileManager.default.fileExists(atPath:Job.url.path) { try FileManager.default.removeItem(at:Job.url) }
            job = nil; destination = nil
        } catch { message = error.localizedDescription }
    }
    func shareClosed() {
        sharing = []
        if job?.share == true { discard() }
    }
    private func finish(_ saved: Job) {
        if saved.share {
            sharing = saved.rows.compactMap { row in row.output.map { saved.shareDir.appendingPathComponent($0) } }
        } else {
            let uncertain = saved.rows.filter { $0.photo == .uncertain }.count
            let missed = saved.rows.filter { $0.photo == .missed }.count
            discard()
            if uncertain > 0 { message = "文件已导出。有 \(uncertain) 张的相册写入结果无法确认，为避免重复未再写入，请在照片中核对。" }
            else if !pageShown { message = "已导出 \(saved.rows.count) 张。" + (missed > 0 ? "\(missed) 张未存入相册。" : "") }
        }
    }

    private func savePhoto(_ file: URL, index: Int, saved: inout Job) async throws -> PadPhotoLibrary.Outcome? {
        let ticket = saved.ticket
        switch saved.rows[index].photo {
        case .none: return nil
        case .saved: return .saved
        case .outside: return .savedWithoutAlbum
        case .uncertain, .missed: return .failed("请在照片中核对已导出的文件。")
        case .saving:
            // Interrupted during the Photos transaction. A positive receipt is
            // sufficient, absence with add-only access tells us nothing.
            let access = PHPhotoLibrary.authorizationStatus(for:.readWrite)
            let identifier = try? String(contentsOf:ticket,encoding:.utf8)
            if let identifier, access == .authorized || access == .limited,
               PHAsset.fetchAssets(withLocalIdentifiers:[identifier],options:nil).count > 0 {
                saved.rows[index].photo = .saved
                return .saved
            }
            if access != .authorized || identifier == nil {
                saved.rows[index].photo = .uncertain
                return .failed("相册写入结果待核对，未重复存入。")
            }
        case .pending: break
        }
        try? FileManager.default.removeItem(at:ticket)
        saved.rows[index].photo = .saving
        try saved.write()
        let outcome = await PadPhotoLibrary.save(file,named:file.lastPathComponent,receipt:ticket)
        switch outcome {
        case .saved: saved.rows[index].photo = .saved
        case .savedWithoutAlbum: saved.rows[index].photo = .outside
        case .denied, .failed: saved.rows[index].photo = .missed
        }
        return outcome
    }

    private func place(_ row: Job.Row, index:Int, in folder:URL, exporter:ExportService, journal:Job,
                       progress:@escaping (RenderProgress) -> Void) async throws -> Job.Row {
        if let name = row.output {
            let url = folder.appendingPathComponent(name)
            if row.finished && !journal.share { return row }
            if FileManager.default.fileExists(atPath:url.path), let hash = row.digest,
               try await Task.detached(operation:{ try EditArchive.digest(url) }).value == hash {
                var done = row; done.placed = true
                return done
            }
            if row.placed && !journal.share { throw CocoaError(.fileNoSuchFile) }
        }
        var done = row
        try await PadActivity.shared.foreground {
            try await exporter.withRenderedPhoto(row.id,recipe:journal.recipe,progress:progress) { file in
                let part = folder.appendingPathComponent(".\(journal.id.uuidString).spkpart")
                defer { try? FileManager.default.removeItem(at:part) }
                let digest = try await Task.detached(priority:.userInitiated) {
                    let fm = FileManager.default
                    if fm.fileExists(atPath:part.path) { try fm.removeItem(at:part) }
                    try fm.copyItem(at:file,to:part)
                    return try EditArchive.digest(part)
                }.value
                try Task.checkCancellation()
                let name = try Job.vacant(row.name,in:folder)
                done.output = name; done.digest = digest
                var reservation = journal
                reservation.rows[index] = done
                try reservation.write()
                try Job.commit(part,to:folder.appendingPathComponent(name))
                done.placed = true
            }
        }
        return done
    }

    func run(exporter:ExportService, update:@escaping (Int,MacExportRun.Line.State) -> Void,
             photos:(PadPhotoLibrary.Outcome,String) -> Void) async {
        guard var saved = job, let folder = destination else { return }
        let activity = PadActivity.shared, owner = activity.begin()
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { activity.end(owner); if scoped { folder.stopAccessingSecurityScopedResource() } }
        var current = 0
        do {
            for i in saved.rows.indices {
                current = i
                try await activity.ready()
                update(i,.running(.init(stage:.decode,fraction:0)))
                let result = try await place(saved.rows[i],index:i,in:folder,exporter:exporter,journal:saved) {
                    update(i,.running($0))
                }
                guard let name = result.output else { throw CocoaError(.fileReadCorruptFile) }
                saved.rows[i] = result
                try saved.write()
                let url = folder.appendingPathComponent(name)
                try await activity.ready()
                if let status = try await savePhoto(url,index:i,saved:&saved) {
                    try saved.write()
                    photos(status,name)
                }
                job = saved
                update(i,.saved(url))
            }
            finish(saved)
        } catch {
            if Task.isCancelled { discard() }
            else {
                update(current,.failed(error.localizedDescription))
                job = try? Job.read()
                message = "导出中断，还差 \(remaining) 张。进度已保留。\n" + error.localizedDescription
            }
        }
    }
}

struct PadExportRecovery: ViewModifier {
    let model: AppServices
    var page = false
    @State private var queue = PadExportQueue.shared
    private var active: Bool { queue.pageShown == page }
    func body(content: Content) -> some View {
        @Bindable var queue = queue
        content
            .onAppear { if page { queue.pageShown = true } }
            .onDisappear { if page { queue.pageShown = false } }
            .task { if !page { queue.onLaunch() } }
            .safeAreaInset(edge:.top) {
                if active && !page && MacExportRun.shared.isRunning {
                    HStack {
                        ProgressView()
                        Text("正在导出 " + MacExportRun.shared.countText)
                        Button("停止") { MacExportRun.shared.stop() }
                    }.padding(8).background(.regularMaterial,in:Capsule())
                }
            }
            .alert("上次导出未完成",isPresented:present($queue.prompt)) {
                Button("接着导") { queue.resume(model) }
                if !queue.isShare { Button("重新选择文件夹") { queue.picking = true } }
                Button("稍后",role:.cancel){}
                Button("不要了",role:.destructive){ queue.discard() }
            } message: {
                if queue.isShare { Text("还差 \(queue.remaining) 张，继续后可以分享。放弃后会清除待分享的副本。") }
                else { Text("上次还有 \(queue.remaining) 张没导完。放弃进度会保留已导出的文件。") }
            }
            .alert("导出",isPresented:Binding(get:{active && queue.message != nil},set:{ if !$0 { queue.message = nil } })) {
                Button("好",role:.cancel){}
            } message: { Text(queue.message ?? "") }
            .fileImporter(isPresented:present($queue.picking),allowedContentTypes:[.folder]) { result in
                if case .success(let folder) = result { queue.resume(model,folder:folder) }
            }
            .sheet(isPresented:Binding(get:{active && !queue.sharing.isEmpty},set:{ if !$0 { queue.sharing = [] } }),onDismiss:{queue.shareClosed()}) {
                SystemShareSheet(items:queue.sharing).ignoresSafeArea()
            }
    }
    private func present(_ source: Binding<Bool>) -> Binding<Bool> {
        Binding(get:{active && source.wrappedValue},set:{source.wrappedValue = $0})
    }
}
#endif
