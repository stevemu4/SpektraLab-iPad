#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation
import SwiftUI
import ImageIO

struct StudioShot: Identifiable {
    let id: String
    let row: MacImage?
    let name: String
    let frameID: UUID?
    init(_ row: MacImage) {
        id = "\(row.id.source.uuidString)/\(row.id.image)/\(row.variant ?? row.id.variant ?? "0")"
        self.row = row
        name = row.fileName
        frameID = row.develop?.frameID
    }
    init(frame: LibraryFrame) {
        id = "frame/" + frame.id.uuidString
        row = nil; name = frame.fileName; frameID = frame.id
    }
}
enum StudioRoute { case roll, grid, one, compare, story, fixed }
enum StudioIssue: LocalizedError {
    case unavailable(String), reason(String)
    var errorDescription: String? {
        switch self {
        case .unavailable(let name): return "无法读取「\(name)」。请回到图库确认原片仍在当前图库中。"
        case .reason(let message): return message
        }
    }
}

@MainActor @Observable
final class PadStudioStore {
    let model: AppServices
    let catalog: any MacLibraryData
    var rows: [StudioShot]
    var current: String
    var route: StudioRoute
    var record = StudioRecord()
    var error: String?
    var notice: String?
    var readOnly = false
    var processing: String?
    var worker: Task<Void,Never>?
    var sampleKeys: [String] = []
    var proof: StudioLook?
    var draft: StudioLook?
    var history: [StudioLook?] = []
    var compareIndices = [0,1]
    var selectedEdition: UUID?
    var dial = StudioDial.stock
    var mono = false
    var step = 1
    var focusKey = ""
    var shotByID: [String:StudioShot] { index }
    @ObservationIgnored private var index: [String:StudioShot] = [:]
    private var map: [String:UUID] = [:]
    @ObservationIgnored private var resolving: [String:Task<UUID?,Never>] = [:]
    @ObservationIgnored let renderer = StudioRenderer()
    @ObservationIgnored let root = ImportService.root.appendingPathComponent("StillStudio",isDirectory:true)
    @ObservationIgnored private var messageTask: Task<Void,Never>?
    private var restored: StudioBook?
    var book: StudioBook {
        get { record.books[record.active] }
        set { record.books[record.active] = newValue }
    }
    var editions: [StudioVersion] { record.versions.filter { $0.book.id == book.id }.reversed() }
    var scene: LibraryFrame? { frame(current) }
    var base: StudioLook { StudioLook(scene?.edit.params ?? FrameEdit.default.params) }
    var candidates: [StudioLook] { record.candidates }
    var choices: [StudioChoice] { StudioRing.choices(draft,base:base,dial:dial,mono:mono,step:step) }
    var canUndoOrder: Bool { restored?.id == book.id }
    var canUndoBatch: Bool { !record.undo.isEmpty && record.undoBook == book.id }
    var file: URL { root.appendingPathComponent("works.json") }

    init(_ model: AppServices, catalog: any MacLibraryData, rows: [MacImage], editor: LibraryFrame? = nil, selection: [MacImage] = []) {
        self.model = model; self.catalog = catalog
        let single = editor.map(StudioShot.init(frame:))
        var shots = rows.filter { !($0.isTrashed || $0.isRemoved || $0.kind == .movie || $0.kind == .pair) }.map(StudioShot.init)
        var start = shots.first?.id ?? ""
        if let editor, let single {
            if let match = shots.first(where:{ $0.frameID == editor.id }) { start = match.id }
            else { shots.insert(single,at:0); start = single.id }
        }
        self.rows = shots; self.current = start; self.route = editor == nil ? .roll : .grid
        index = Dictionary(shots.map { ($0.id,$0) },uniquingKeysWith:{a,_ in a})
        if FileManager.default.fileExists(atPath:file.path) {
            do {
                let r = try JSONDecoder().decode(StudioRecord.self,from:Data(contentsOf:file))
                guard r.schema == 1, r.books.indices.contains(r.active), r.candidates.count <= 4,
                      r.books.allSatisfy({ Set($0.order).count == $0.order.count }) else {
                    throw StudioIssue.reason("作品索引来自另一版本。")
                }
                record = r
            } catch {
                readOnly = true; self.error = "无法打开作品索引，已保留原文件，本次仅可预览。"
            }
        }
        for item in shots {
            if let f = item.frameID ?? record.frames[item.id] { map[item.id] = f }
        }
        if let editor { map[start] = editor.id; reset(editor) }
        if !selection.isEmpty && !readOnly {
            let ids = selection.map(StudioShot.init).map(\.id).filter { index[$0] != nil }
            if !ids.isEmpty {
                if let i = record.books.firstIndex(where:{ Set($0.order) == Set(ids) }) { record.active = i }
                else {
                    if !book.order.isEmpty || !editions.isEmpty { newBook() }
                    book.order = ids
                    for key in ids { protect(key) }
                }
                current = ids[0]; focusKey = current; route = .story; _ = persist()
            }
        }
        updateSamples()
    }

    func expand() async {
        guard catalog.total > rows.count else { return }
        await catalog.loadAll()
        guard !Task.isCancelled else { return }
        for row in catalog.images where !row.isTrashed && !row.isRemoved && row.kind != .movie && row.kind != .pair {
            let shot = StudioShot(row)
            if index[shot.id] == nil { index[shot.id] = shot; rows.append(shot) }
        }
        updateSamples()
    }

    func protect(_ key: String) {
        if let f = frame(key), f.edit.appliesFilm { book.locked.insert(key) }
    }
    func updateSamples() {
        let pool = book.order.count >= 3 ? book.order : rows.map(\.id)
        var keys = [current].filter { !$0.isEmpty }
        if !pool.isEmpty {
            for k in [pool[pool.count/2],pool[pool.count-1]] + pool where keys.count < 3 && !keys.contains(k) && index[k] != nil {
                keys.append(k)
            }
        }
        sampleKeys = keys
    }
    func frame(_ key: String) -> LibraryFrame? {
        guard let item = index[key], item.row?.isOffline != true, let id = item.frameID ?? map[key] ?? record.frames[key] else { return nil }
        return model.library.frame(id)
    }
    func resolve(_ key: String) async -> LibraryFrame? {
        if let f = frame(key) { return f }
        guard let item = index[key], let row = item.row, !row.isOffline else { return nil }
        if let pending = resolving[key] { return model.library.frame(await pending.value) }
        let task = Task { [catalog] in
            try? await catalog.frames(for:[row.id],focus:row.id).frames[row.id]
        }
        resolving[key] = task
        let id = await task.value
        resolving[key] = nil
        guard let id else { return nil }
        map[key] = id
        return model.library.frame(id)
    }

    func message(_ text: String) {
        notice = text
        messageTask?.cancel()
        messageTask = Task { [weak self] in
            try? await Task.sleep(for:.seconds(2.4))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    @discardableResult func persist() -> Bool {
        guard !readOnly else { error = "作品索引暂时只读。"; return false }
        do {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            for key in book.order {
                if let id = map[key] { record.frames[key] = id }
                if let name = index[key]?.name { record.names[key] = name }
            }
            let bytes = try JSONEncoder().encode(record)
            try bytes.write(to:file,options:.atomic)
            return true
        } catch {
            self.error = "作品没有存下，改动仍在内存中。请检查可用空间后重试。\n" + error.localizedDescription
            return false
        }
    }

    func reset(_ frame: LibraryFrame) {
        let edit = model.openSession(frame.id)?.edit ?? frame.edit
        draft = edit.appliesFilm ? StudioLook(edit.params) : nil
        history.removeAll()
        mono = draft?.stock?.isMonochrome == true
        dial = .stock
    }
    func open(_ key: String, grid: Bool = false) {
        guard processing == nil else { return }
        processing = "正在读取照片"
        worker = Task {
            defer { processing = nil }
            guard let f = await resolve(key), !f.isComposite else {
                if !Task.isCancelled { error = StudioIssue.unavailable(index[key]?.name ?? key).localizedDescription }
                return
            }
            guard !Task.isCancelled else { return }
            current = key; reset(f); updateSamples(); route = grid ? .grid : .one
        }
    }
    func choose(_ look: StudioLook) {
        if draft != look { history.append(draft) }
        draft = look
        mono = look.stock?.isMonochrome == true
        if !look.prints && (dial == .paper || dial == .colour) { dial = .stock }
    }
    func undoLook() {
        guard !history.isEmpty else { return }
        draft = history.removeLast()
        mono = draft?.stock?.isMonochrome == true; dial = .stock
    }
    func pin(_ look: StudioLook, replace: Int? = nil) {
        guard !candidates.contains(look) else { message("这份配方已经夹住了"); return }
        if let replace { record.candidates[replace] = look }
        else if candidates.count < 4 { record.candidates.append(look) }
        else { return }
        compareIndices = Array(candidates.indices)
        if persist() { message("已夹住配方 " + String(["A","B","C","D"][replace ?? candidates.count-1])) }
    }
    func mark(_ key: String, _ value: Int) {
        let first = !book.order.contains(key)
        book.mark(key,value)
        if value == 1 && first { protect(key) }
        persist()
    }
    func newBook() {
        var b = StudioBook()
        b.name = "作品 \(record.books.count+1)"
        record.books.append(b); record.active = record.books.count-1
        focusKey = ""; proof = nil; persist()
    }
    func reorder(_ key: String, to position: Int) {
        guard book.order.indices.contains(position) else { return }
        restored = book; book.move(key,to:position); focusKey = key; persist()
    }
    func undoOrder() {
        guard let old = restored, old.id == book.id, Set(old.order) == Set(book.order) else { return }
        book.order = old.order; restored = nil; persist()
    }
    func look(_ key: String) -> StudioLook? {
        guard let f = frame(key) else { return nil }
        let e = model.openSession(f.id)?.edit ?? f.edit
        return e.appliesFilm ? StudioLook(e.params) : nil
    }
    func target(_ key: String, _ value: StudioLook) -> StudioLook? {
        guard !book.locked.contains(key) else { return nil }
        if book.adjusted.contains(key), let base = book.base, let own = look(key) {
            return value.shifted(from:base,keeping:own)
        }
        return value
    }

    func apply(_ value: StudioLook, keys: [String], batch: Bool) {
        guard !readOnly, processing == nil, !model.exporter.isExporting else { error = "当前无法写入，请等待导出完成。"; return }
        let targets = keys.filter { !batch || !book.locked.contains($0) }
        guard !targets.isEmpty else { message("没有需要套用的照片"); return }
        processing = "正在检查原片"
        worker = Task {
            defer { processing = nil }
            var plan: [StudioUndo] = []
            for (i,key) in targets.enumerated() {
                processing = "正在检查 \(i+1) / \(targets.count)"
                guard let f = await resolve(key), !f.isComposite, let e = model.library.frame(f.id)?.edit else {
                    error = "还有照片无法读取，整组尚未更改。"; return
                }
                if Task.isCancelled { return }
                let now = model.openSession(f.id)?.edit ?? e
                let new = batch ? (target(key,value) ?? value) : value
                if StudioLook(now.params) != new || !now.appliesFilm {
                    plan.append(StudioUndo(id:f.id,before:StudioLook(now.params),enabled:now.appliesFilm,expected:new,expectedEnabled:true))
                }
            }
            guard !Task.isCancelled else { return }
            guard !plan.isEmpty else { message("当前照片已采用这份配方"); return }
            guard Set(plan.map(\.id)).count == plan.count else { error = "组照包含重复原片，请先检查版本。"; return }
            let previous = record
            record.undo = plan; record.undoBook = book.id; record.priorBase = book.base
            if batch { book.base = value }
            else if let key = keys.first,book.order.contains(key),!book.adjusted.contains(key) { book.locked.insert(key) }
            record.recent = [value.film] + record.recent.filter { $0 != value.film }.prefix(15)
            guard persist() else { record = previous; return }
            model.library.batch {
                for item in plan {
                    model.change(item.id,as:.preset,.adjustment) { e in e = item.expected.applied(to:e) }
                }
            }
            model.library.flush()
            if !batch { draft = value; history.removeAll() }
            proof = nil
            message(batch ? "已套用 \(plan.count) 张，跳过 \(keys.count-targets.count) 张锁定照片" : "已应用到这张照片")
        }
    }

    func revert() {
        guard canUndoBatch,!model.exporter.isExporting,!readOnly,processing == nil else { return }
        for item in record.undo {
            guard let e = model.openSession(item.id)?.edit ?? model.library.frame(item.id)?.edit,
                  e.appliesFilm == item.expectedEnabled, StudioLook(e.params) == item.expected else {
                error = "有照片后来又调整过。为保护更改，本次未撤销。"; return
            }
        }
        model.library.batch {
            for item in record.undo {
                model.change(item.id,as:.develop,.adjustment) { e in
                    e = item.before.applied(to:e)
                    e.setAppliesFilm(item.enabled)
                }
            }
        }
        model.library.flush()
        book.base = record.priorBase; record.undo = []; record.undoBook = nil
        if let f = scene { reset(f) }
        if persist() { message("已撤销上次套用") }
    }
}
#endif
