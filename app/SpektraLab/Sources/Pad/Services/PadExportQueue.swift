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
        var failure: String?
        var finished: Bool { failure == nil && placed && photo != .pending && photo != .saving }
    }
    let id: UUID
    let recipe: ExportRecipe
    var bookmark: Data?
    var rows: [Row]
    // Edits are immutable. Keep them out of the frequently rewritten progress
    // file, and only publish the reference after the sidecar is complete.
    var editDigest: String?
    var build: String?
    var editFile: URL { ImportService.root.appendingPathComponent("ExportEdits-" + id.uuidString + ".json") }
    func ticket(for index:Int) -> URL { ticket.appendingPathExtension(String(index)) }
    mutating func freeze(_ edits:[UUID:FrameEdit]) throws {
        try FileManager.default.createDirectory(at:ImportService.root,withIntermediateDirectories:true)
        try JSONEncoder().encode(edits).write(to:editFile,options:.atomic)
        editDigest = try EditArchive.digest(editFile)
        build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
    }
    func frozen() throws -> [UUID:FrameEdit] {
        guard let digest = editDigest, try EditArchive.digest(editFile) == digest else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode([UUID:FrameEdit].self,from:Data(contentsOf:editFile))
    }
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
    var showingFailures = false
    var failures: [Job.Row] { job?.rows.filter { $0.failure != nil } ?? [] }
    var canSharePartial: Bool { isShare && job?.rows.contains(where: \.finished) == true }
    var resumeDescription: String {
        guard let job else { return "无法读取进度。结束本次导出会保留已写入文件夹的照片。" }
        let count = job.rows.count - job.remaining
        var info = "已导出 \(count) 张，还有 \(job.remaining) 张待处理。"
        if !failures.isEmpty { info += "\n\(failures.count) 张失败，可查看原因并单独重试。" }
        if job.editDigest == nil { info += "\n旧任务没有调整快照，未完成的照片将按继续时的调整导出。" }
        else if let build = job.build, let now = Bundle.main.infoDictionary?["CFBundleVersion"] as? String, build != now {
            info += "\n任务来自 Build \(build)，将用当前版本处理原有调整。"
        }
        return info + (isShare ? "\n结束后会清除待分享副本。" : "\n结束后保留已导出的文件。")
    }
    func outputName(_ i:Int) -> String? {
        guard let job, job.rows.indices.contains(i) else { return nil }
        return job.rows[i].output ?? job.rows[i].name
    }
    var pageShown = false
    var message: String?
    var sharing: [URL] = []
    private var loaded = false
    private var resuming = false
    private var job: Job?
    private var destination: URL?
    var remaining: Int { job?.remaining ?? 0 }
    var hasJob: Bool { job != nil }
    var retryOnly: Bool { remaining > 0 && failures.count == remaining }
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
            prompt = true
        } catch { job = nil; prompt = true }
    }

    func resume(_ model: AppServices, folder: URL? = nil) {
        guard let saved = job, !MacExportRun.shared.isRunning, !model.exporter.isExporting else { return }
        guard let folder = folder ?? saved.target() else { picking = true; return }
        resuming = true
        defer { resuming = false }
        let began = MacExportRun.shared.start(saved.rows.map(\.id),recipe:saved.recipe,
                                             folder:saved.share ? nil : folder,exporter:model.exporter)
        if !began && message == nil { message = "暂时无法继续，导出进度已保留。" }
    }

    func prepare(_ batch: ExportService.Batch,folder: URL?,exporter: ExportService) -> Bool {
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
            if saved.editDigest == nil {
                // Older journals had no edit snapshot. Make that limitation
                // explicit in the recovery prompt and freeze once on upgrade.
                var edits:[UUID:FrameEdit] = [:]
                for row in saved.rows where edits[row.id] == nil { edits[row.id] = exporter.exportEdit(row.id) }
                try saved.freeze(edits)
                if let i = saved.rows.firstIndex(where:{ $0.photo == .saving }),
                   FileManager.default.fileExists(atPath:saved.ticket.path),
                   !FileManager.default.fileExists(atPath:saved.ticket(for:i).path) {
                    try FileManager.default.copyItem(at:saved.ticket,to:saved.ticket(for:i))
                }
            }
            do { try saved.write() }
            catch {
                if !resuming { try? FileManager.default.removeItem(at:saved.editFile) }
                throw error
            }
            prompt = false
            destination = folder ?? saved.shareDir
            job = saved
            return true
        } catch { message = "未能保存导出进度。\n" + error.localizedDescription; return false }
    }

    func discard() {
        do {
            // Retire the journal before removing anything it references.
            if FileManager.default.fileExists(atPath:Job.url.path) { try FileManager.default.removeItem(at:Job.url) }
            if let job {
                try? FileManager.default.removeItem(at:job.ticket)
                for i in job.rows.indices where job.rows[i].photo != .none {
                    try? FileManager.default.removeItem(at:job.ticket(for:i))
                }
                try? FileManager.default.removeItem(at:job.editFile)
                if job.share { try? FileManager.default.removeItem(at:job.shareDir) }
            }
            job = nil; destination = nil; prompt = false
        } catch { message = error.localizedDescription }
    }
    func shareClosed() {
        sharing = []
        guard let job, job.share else { return }
        if job.remaining == 0 { discard() } else { prompt = true }
    }
    func shareFiles() {
        guard let job, job.share else { return }
        sharing = job.rows.filter(\.finished).compactMap { row in
            guard let name = row.output else { return nil }
            let url = job.shareDir.appendingPathComponent(name)
            return FileManager.default.fileExists(atPath:url.path) ? url : nil
        }
        if sharing.isEmpty { message = "没有可分享的文件，请重新检查导出进度。" }
    }
    private func finish(_ saved: Job) {
        job = saved
        if saved.remaining > 0 { prompt = true; return }
        if saved.share { shareFiles(); return }
        let uncertain = saved.rows.filter { $0.photo == .uncertain }.count
        let missed = saved.rows.filter { $0.photo == .missed }.count
        discard()
        if uncertain > 0 { message = "文件已导出。有 \(uncertain) 张的相册写入结果无法确认，为避免重复未再写入，请在照片中核对。" }
        else if !pageShown { message = "已导出 \(saved.rows.filter(\.finished).count) 张。" + (missed > 0 ? "\(missed) 张未存入相册。" : "") }
    }

    private func savePhoto(_ file: URL, index: Int, saved: inout Job) async throws -> PadPhotoLibrary.Outcome? {
        let ticket = saved.ticket(for:index)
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
        // A security-scoped Files/iCloud URL may not be readable by the Photos
        // daemon. Hand it a private, complete file valid until performChanges ends.
        let local = ExportService.folder.appendingPathComponent(UUID().uuidString,isDirectory:true)
        let copy = local.appendingPathComponent(file.lastPathComponent)
        defer { try? FileManager.default.removeItem(at:local) }
        try await Task.detached(priority:.utility) {
            try FileManager.default.createDirectory(at:local,withIntermediateDirectories:true)
            try FileManager.default.copyItem(at:file,to:copy)
        }.value
        try await PadActivity.shared.ready()
        if FileManager.default.fileExists(atPath:ticket.path) { try FileManager.default.removeItem(at:ticket) }
        saved.rows[index].photo = .saving
        try checkpoint(saved)
        let outcome = await PadPhotoLibrary.save(copy,named:file.lastPathComponent,receipt:ticket)
        switch outcome {
        case .saved: saved.rows[index].photo = .saved
        case .savedWithoutAlbum: saved.rows[index].photo = .outside
        case .denied, .failed: saved.rows[index].photo = .missed
        }
        return outcome
    }

    private func place(_ row: Job.Row, index:Int, in folder:URL, exporter:ExportService, journal:Job, snapshot:FrameEdit?,
                       progress:@escaping (RenderProgress) -> Void) async throws -> Job.Row {
        if let name = row.output {
            let url = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath:url.path), let hash = row.digest,
               try await Task.detached(operation:{ try EditArchive.digest(url) }).value == hash {
                var done = row; done.placed = true
                return done
            }
            // Never overwrite or silently count a missing/replaced file. An
            // explicit retry may render another file, preserving the Photos receipt.
            if row.placed && row.failure == nil { throw RowIssue(reason:"导出的文件已被移动、删除或替换。") }
        }
        guard let snapshot, exporter.exportEdit(row.id) != nil else {
            throw RowIssue(reason:"图库中找不到这张照片或原有调整。")
        }
        var done = row
        done.placed = false
        done.failure = nil
        try await PadActivity.shared.foreground {
            try await exporter.withRenderedPhoto(row.id,recipe:journal.recipe,snapshot:snapshot,progress:progress) { file in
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
                try self.checkpoint(reservation)
                try Job.commit(part,to:folder.appendingPathComponent(name))
                done.placed = true
            }
        }
        return done
    }

    private struct RowIssue: LocalizedError {
        var reason:String
        var errorDescription:String? { reason }
    }
    private struct JournalIssue: LocalizedError {
        var reason:String
        var errorDescription:String? { "无法记录进度。" + reason }
    }
    private func checkpoint(_ saved:Job) throws {
        do { try saved.write() } catch { throw JournalIssue(reason:error.localizedDescription) }
    }
    private static func checkFolder(_ folder:URL) throws {
        var dir:ObjCBool = false
        guard FileManager.default.fileExists(atPath:folder.path,isDirectory:&dir),dir.boolValue else {
            throw JournalIssue(reason:"导出文件夹暂时无法访问。")
        }
    }
    private static func global(_ issue:Error) -> Bool {
        if issue is JournalIssue { return true }
        let e = issue as NSError
        if e.domain == NSCocoaErrorDomain,
           [CocoaError.fileWriteOutOfSpace, .fileWriteVolumeReadOnly, .fileWriteNoPermission].contains(CocoaError.Code(rawValue:e.code)) { return true }
        if e.domain == NSPOSIXErrorDomain, [ENOSPC,EDQUOT,EROFS,ENODEV,ENXIO].contains(Int32(clamping:e.code)) { return true }
        if let cause = e.userInfo[NSUnderlyingErrorKey] as? NSError, cause !== e {
            return global(cause)
        }
        return false
    }

    func run(exporter:ExportService, update:@escaping (Int,MacExportRun.Line.State) -> Void,
             photos:(PadPhotoLibrary.Outcome,String) -> Void) async {
        guard var saved = job, let folder = destination else { return }
        let activity = PadActivity.shared, owner = activity.begin()
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { activity.end(owner); if scoped { folder.stopAccessingSecurityScopedResource() } }
        var current = 0
        do {
            let snapshots = try saved.frozen()
            for i in saved.rows.indices {
                current = i
                try await activity.ready()
                try Self.checkFolder(folder)
                update(i,.running(.init(stage:.decode,fraction:0)))
                do {
                    var result = try await place(saved.rows[i],index:i,in:folder,exporter:exporter,
                                                 journal:saved,snapshot:snapshots[saved.rows[i].id]) {
                        update(i,.running($0))
                    }
                    guard let name = result.output else { throw CocoaError(.fileReadCorruptFile) }
                    result.failure = nil
                    if saved.rows[i].placed != result.placed || saved.rows[i].failure != nil {
                        saved.rows[i] = result
                        try checkpoint(saved)
                    }
                    let url = folder.appendingPathComponent(name)
                    try await activity.ready()
                    let needsReceipt = result.photo == .pending || result.photo == .saving
                    if let status = try await savePhoto(url,index:i,saved:&saved) {
                        if needsReceipt { try checkpoint(saved) }
                        photos(status,name)
                    }
                    update(i,.saved(url))
                } catch {
                    try Task.checkCancellation()
                    try Self.checkFolder(folder)
                    if Self.global(error) { throw error }
                    // One bad source must not strand the tail. Persist the
                    // failure exactly like a success, even on the last row.
                    saved.rows[i].failure = error.localizedDescription
                    try checkpoint(saved)
                    update(i,.failed(error.localizedDescription))
                }
            }
            // Reconcile actual delivery, including a file removed after its
            // turn. Never use the original number of requests as a success count.
            try await activity.ready()
            try Self.checkFolder(folder)
            var dirty = false
            for i in saved.rows.indices where saved.rows[i].finished {
                guard let name = saved.rows[i].output,
                      FileManager.default.fileExists(atPath:folder.appendingPathComponent(name).path) else {
                    let why = "导出后找不到这个文件，请检查文件夹。"
                    saved.rows[i].failure = why
                    update(i,.failed(why))
                    dirty = true
                    continue
                }
            }
            if dirty { try checkpoint(saved) }
            finish(saved)
        } catch {
            // The on-disk reservation may be newer than the in-memory row
            // (paused between rename and the next checkpoint).
            job = (try? Job.read()) ?? saved
            if Task.isCancelled { prompt = true }
            else {
                update(current,.failed(error.localizedDescription))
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
                        Button("暂停") { MacExportRun.shared.stop() }
                    }.padding(8).background(.regularMaterial,in:Capsule())
                }
            }
            .alert(queue.failures.isEmpty ? "上次导出未完成" : "部分照片未导出",isPresented:present($queue.prompt)) {
                if queue.hasJob {
                    Button(queue.retryOnly ? "重试失败的" : "接着导") { queue.resume(model) }
                    if !queue.failures.isEmpty { Button("查看失败照片") { queue.showingFailures = true } }
                    if queue.canSharePartial { Button("分享已完成的") { queue.shareFiles() } }
                    if !queue.isShare { Button("重新选择文件夹") { queue.picking = true } }
                }
                Button("稍后",role:.cancel){}
                Button("结束这次导出",role:.destructive){ queue.discard() }
            } message: { Text(queue.resumeDescription) }
            .sheet(isPresented:present($queue.showingFailures),onDismiss:{ queue.prompt = true }) {
                NavigationStack {
                    List {
                        ForEach(Array(queue.failures.enumerated()),id:\.offset) { _, row in
                            VStack(alignment:.leading,spacing:4) {
                                Text(row.output ?? row.name).font(.headline)
                                Text(row.failure ?? "").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .navigationTitle("未导出的照片")
                    .toolbar { Button("完成") { queue.showingFailures = false } }
                }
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
