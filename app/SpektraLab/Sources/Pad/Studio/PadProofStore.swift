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
    var pendingBatch: StudioPlan?
    var confirmExit = false
    var freezing = false
    var confirmStop = false
    var pendingPrint: StudioPrint?
    var pendingCount = 0
    private var draftSource: FrameEdit?
    private var draftID: UUID?
    func hasDraft(_ key:String) -> Bool {
        guard let id = index[key]?.frameID ?? map[key] ?? record.frames[key], let saved = record.drafts[id] else { return false }
        let edit = model.openSession(id)?.edit ?? model.library.frame(id)?.edit
        return edit == saved.source
    }
    private func remember() {
        guard !readOnly, let source = draftSource, let id = draftID else { return }
        if let trial = draft, !source.appliesFilm || trial != StudioLook(source.params) {
            record.drafts[id] = StudioDraft(source:source,trial:trial)
            record.frames[current] = id
        } else { record.drafts[id] = nil }
        persist()
    }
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
        if look(key) != nil { book.locked.insert(key) }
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
        draftSource = edit
        draftID = frame.id
        if let old = record.drafts[frame.id], old.source == edit {
            draft = old.trial
        } else {
            if record.drafts.removeValue(forKey:frame.id) != nil {
                if !readOnly { persist() }
                message("照片已有新调整，已使用最新效果")
            }
            draft = edit.appliesFilm ? StudioLook(edit.params) : nil
        }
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
        remember()
        mono = look.stock?.isMonochrome == true
        if !look.prints && (dial == .paper || dial == .colour) { dial = .stock }
    }
    func undoLook() {
        guard !history.isEmpty else { return }
        draft = history.removeLast()
        remember()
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
    func protected(_ key: String, all: Bool) -> Bool {
        guard all, !book.order.contains(key), let f = frame(key), let old = look(key) else { return false }
        return book.applied?[key] != StudioReceipt(id:f.id,look:old)
    }
    func target(_ key: String, _ value: StudioLook, all: Bool = false) -> StudioLook? {
        guard frame(key) != nil, !book.locked.contains(key), !book.rejected.contains(key), !protected(key,all:all) else { return nil }
        if book.adjusted.contains(key), let base = book.base, let own = look(key) {
            return value.shifted(from:base,keeping:own)
        }
        return value
    }

    // Only the explicit whole-roll action reaches unpicked photos. A changed recipe, even
    // with an unchanged total, needs a fresh confirmation before writing the first frame.
    func outline(_ value: StudioLook, keys: [String], all: Bool) -> StudioPlan {
        var result = StudioPlan(keys:keys,all:all,look:value,bookID:book.id)
        for key in keys where !book.rejected.contains(key) {
            if book.locked.contains(key) { result.locked += 1; continue }
            if protected(key,all:all) { result.protected += 1; continue }
            guard let f = frame(key), let new = target(key,value,all:all) else { continue }
            let e = model.openSession(f.id)?.edit ?? f.edit
            if e.appliesFilm && StudioLook(e.params) == new { result.unchanged += 1; continue }
            result.changes.append(StudioUndo(key:key,id:f.id,before:StudioLook(e.params),enabled:e.appliesFilm,
                                             expected:new,expectedEnabled:true))
        }
        return result
    }
    func countAvailable(_ keys:[String]) async {
        guard proof != nil else { return }
        for key in keys where !book.locked.contains(key) && !book.rejected.contains(key) && frame(key) == nil {
            if Task.isCancelled || processing != nil || proof == nil { return }
            _ = await resolve(key)
            await Task.yield()
        }
    }
    func batchCount(_ keys:[String], all:Bool) -> String {
        guard let proof else { return "" }
        let unresolved = keys.contains { !book.rejected.contains($0) && !book.locked.contains($0) && frame($0) == nil }
        return unresolved ? " · 核对原片" : " \(outline(proof,keys:keys,all:all).changes.count) 张"
    }
    func ask(_ keys:[String], all:Bool) {
        guard let proof, !readOnly, processing == nil else { return }
        guard !keys.isEmpty else { message("没有可套用的照片"); return }
        processing = "正在核对原片"
        worker = Task {
            defer { processing = nil }
            for key in keys where !book.locked.contains(key) && !book.rejected.contains(key) {
                guard !Task.isCancelled else { return }
                guard let f = await resolve(key), !f.isComposite else {
                    if !Task.isCancelled { error = "有照片无法核实，整组尚未更改。" }
                    return
                }
            }
            guard !Task.isCancelled else { return }
            pendingBatch = outline(proof,keys:keys,all:all)
        }
    }
    func confirm(_ accepted: StudioPlan) {
        guard !model.exporter.isExporting, !readOnly, processing == nil, book.id == accepted.bookID,
              proof == accepted.look else { message("当前状态已变化，请重新试印"); return }
        let keys = accepted.all ? rows.map(\.id) : book.order
        let now = outline(accepted.look,keys:keys,all:accepted.all)
        guard now == accepted, !keys.contains(where: {
            !book.locked.contains($0) && !book.rejected.contains($0) && frame($0) == nil
        }) else { message("照片已有改变，请重新确认范围"); return }
        commit(now.changes,value:accepted.look,batch:true)
    }
    func apply(_ value: StudioLook, keys: [String], batch: Bool) {
        guard !batch else { ask(keys,all:false); return }
        guard !readOnly, processing == nil, !model.exporter.isExporting else { error = "当前无法写入，请等待导出完成。"; return }
        guard let key = keys.first, let f = frame(key), !f.isComposite else { error = "当前照片不可用"; return }
        let now = model.openSession(f.id)?.edit ?? f.edit
        guard draftID == f.id, draftSource == now else { reset(f); message("照片已有新调整，请重新试片"); return }
        guard !now.appliesFilm || StudioLook(now.params) != value else {
            record.drafts[f.id] = nil; reset(f); persist(); message("当前照片已采用这份配方"); return
        }
        commit([StudioUndo(key:key,id:f.id,before:StudioLook(now.params),enabled:now.appliesFilm,
                           expected:value,expectedEnabled:true)],value:value,batch:false)
    }
    private func commit(_ plan:[StudioUndo],value:StudioLook,batch:Bool) {
        guard !plan.isEmpty else { message("没有需要套用的照片"); return }
        guard Set(plan.map(\.id)).count == plan.count else { error = "组照包含重复原片，请先检查版本。"; return }
        guard beginWrite(.init(bookID:book.id,rows:plan,value:value,batch:batch)) else { return }
        model.library.batch {
            for item in plan {
                model.change(item.id,as:.preset,.adjustment) { e in e = item.expected.applied(to:e) }
            }
        }
        guard model.library.flush() else {
            error = "图库没有写入成功，调整仍在内存中。请重试保存。"; return
        }
        finishWrite()
    }

    private func beginWrite(_ intent: StudioWrite) -> Bool {
        guard record.writing == nil else { error = "请先重试保存上次的调整。"; return false }
        record.writing = intent
        if persist() { return true }
        record.writing = nil
        return false
    }

    func finishWrite() {
        guard !readOnly, model.library.saveFailure == nil, let change = record.writing,
              let i = record.books.firstIndex(where:{ $0.id == change.bookID }) else { return }
        var result = record.books[i]
        let allApplied = change.rows.allSatisfy { item in
            guard let edit = model.openSession(item.id)?.edit ?? model.library.frame(item.id)?.edit else { return false }
            let enabled = change.reversing ? item.enabled : item.expectedEnabled
            let expected = change.reversing ? item.before : item.expected
            return edit.appliesFilm == enabled && (!enabled || StudioLook(edit.params) == expected)
        }
        record.writing = nil
        guard allApplied else {
            // A failed flush or independent edit cannot grant permission for a later batch.
            for row in change.rows { if let key = row.key { result.applied?[key] = nil } }
            record.books[i] = result
            if persist() { message("上次套用未完整保存，已保留图库当前效果，请核对照片") }
            return
        }
        if let value = change.value {
            record.undo = change.rows; record.undoBook = result.id; record.priorBase = result.base
            record.previousReceipts = result.applied
            var owned = result.applied ?? [:]
            for item in change.rows {
                record.drafts[item.id] = nil
                guard let key = item.key else { continue }
                if change.batch { owned[key] = StudioReceipt(id:item.id,look:item.expected) }
                else {
                    owned[key] = nil
                    if result.order.contains(key),!result.adjusted.contains(key) { result.locked.insert(key) }
                }
            }
            result.applied = owned
            if change.batch { result.base = value }
            record.recent = [value.film] + record.recent.filter { $0 != value.film }.prefix(15)
            proof = nil
        } else {
            result.applied = record.previousReceipts; record.previousReceipts = nil
            result.base = record.priorBase; record.undo = []; record.undoBook = nil
        }
        record.books[i] = result
        if let f = scene, change.rows.contains(where:{$0.id == f.id}) { reset(f) }
        if persist() {
            if change.reversing { message("已撤销上次套用") }
            else { message(change.batch ? "已套用 \(change.rows.count) 张" : "已应用到这张照片") }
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
        guard beginWrite(.init(bookID:book.id,rows:record.undo,value:nil,batch:false)) else { return }
        model.library.batch {
            for item in record.undo {
                model.change(item.id,as:.develop,.adjustment) { e in
                    e = item.before.applied(to:e)
                    e.setAppliesFilm(item.enabled)
                }
            }
        }
        guard model.library.flush() else { error = "撤销尚未保存，请重试。"; return }
        finishWrite()
    }
}
#endif
