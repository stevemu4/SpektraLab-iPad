// Compile the actual Studio store and edit models against an in-memory library.
// All works.json IO goes to the runner's private temporary directory.
import Foundation

struct MacImage {
    struct ID: Hashable { var source = UUID(); var image = "a"; var variant: String? }
    enum Kind { case movie, pair, raw }
    struct Info { var frameID: UUID }
    var id = ID()
    var variant: String?
    var fileName = "a.dng"
    var develop: Info?
    var isTrashed = false, isRemoved = false, isOffline = false
    var kind = Kind.raw
}
struct LibraryFrame {
    var id = UUID()
    var edit: FrameEdit
    var fileName = "a.dng"
    var isComposite = false
}
struct ImportService { static let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath) }
struct StudioPrint {}
struct StudioMissingPrint {}
// This harness checks proof persistence. The print suite exercises the
// production recovery and validation paths with corrupt inputs and editions.
extension PadStudioStore {
    func loadPrintIndex() {
        guard FileManager.default.fileExists(atPath:file.path) else { return }
        do { record = try JSONDecoder().decode(StudioRecord.self,from:Data(contentsOf:file)) }
        catch { readOnly = true; self.error = error.localizedDescription }
    }
}
struct StudioRenderer {}
@MainActor final class AppServices {
    enum Source { case preset, develop }
    enum Action { case adjustment }
    var exporter: AppServices { self }
    var library: AppServices { self }
    var isExporting = false
    var saveFailure: String?
    var items = [UUID:LibraryFrame]()
    var sessions = [UUID:LibraryFrame]()
    func openSession(_ id:UUID) -> LibraryFrame? { sessions[id] }
    func frame(_ id:UUID?) -> LibraryFrame? { id.flatMap { items[$0] } }
    func batch(_ changes:()->Void) { changes() }
    func change(_ id:UUID, as source:Source, _ action:Action, _ update:(inout FrameEdit)->Void) {
        update(&items[id]!.edit)
    }
    func flush() -> Bool { saveFailure == nil }
}
@MainActor protocol MacLibraryData {
    var images: [MacImage] { get }
    var total: Int { get }
    func loadAll() async
    func frames(for ids:[MacImage.ID], focus:MacImage.ID) async throws -> (frames:[MacImage.ID:UUID],files:[URL])
}
@MainActor final class Catalog: MacLibraryData {
    let model: AppServices
    var images: [MacImage] = []
    var total: Int { images.count }
    var calls = 0
    var duringResolve: (() -> Void)?
    init(_ model: AppServices) { self.model = model }
    func loadAll() async {}
    func frames(for ids:[MacImage.ID], focus:MacImage.ID) async throws -> (frames:[MacImage.ID:UUID],files:[URL]) {
        calls += 1
        await Task.yield()
        var edit = FrameEdit.default
        edit.setAppliesFilm(false)
        let f = LibraryFrame(edit:edit)
        model.items[f.id] = f
        duringResolve?()
        return ([focus:f.id],[])
    }
}

@main struct Review {
    @MainActor static func main() async throws {
        var failures = 0, checks = 0
        func check(_ ok:Bool, _ label:String) {
            checks += 1
            if !ok { print("FAIL \(label)"); failures += 1 }
        }
        let m = AppServices(), c = Catalog(m)
        var off = FrameEdit.default
        off.setAppliesFilm(false)
        let f = LibraryFrame(edit:off)
        m.items[f.id] = f
        let shot = MacImage(develop:.init(frameID:f.id))
        c.images = [shot]
        let s = PadStudioStore(m,catalog:c,rows:c.images,editor:f)
        let key = s.current
        let portra = StudioLook(off.params).loaded("kodak_portra_400")
        var tri = portra.loaded("kodak_tri_x_400")
        tri.exposure = 1.5
        check(tri.stock != nil, "real stock catalog")
        s.open(key)
        check(s.route == .one && s.processing == nil && !s.opening, "known frame opens without veil")
        s.mark(key,1)
        s.choose(portra)
        var reported = off
        reported.rawExposureFacts = .init(sourcePath:"a.dng",treatment:reported.decode.rawExposureTreatment,
            decoderVersion:"1",baselineExposureEV:0,initialExposureEV:0,initialShadowBias:0,appliedExposureEV:0,
            appliedShadowBias:0,captureBiasEV:nil,captureISO:nil,captureSeconds:nil,captureFNumber:nil)
        m.items[f.id]!.edit = reported
        check(s.hasDraft(key), "first RAW readback")
        _ = reported.decode.takeCamera(temperature:6100,tint:12)
        reported.solvedEV = 1.25
        reported.placementNeedsFit = true
        m.items[f.id]!.edit = reported
        let restored = PadStudioStore(m,catalog:c,rows:c.images,editor:m.items[f.id]!)
        check(restored.draft == portra && restored.hasDraft(key), "restart after WB and meter")
        // Apply in the original session, without resetting to the newer machine readings.
        s.apply(portra,keys:[key],batch:false)
        check(s.look(key) == portra && s.book.locked.contains(key), "apply after reports")
        let durable = try JSONDecoder().decode(StudioRecord.self,from:Data(contentsOf:s.file))
        check(durable.undo.first?.priorLocked == false, "durable automatic lock metadata")
        var legacy = try JSONSerialization.jsonObject(with:Data(contentsOf:s.file)) as! [String:Any]
        var oldUndo = legacy["undo"] as! [[String:Any]]
        oldUndo[0].removeValue(forKey:"priorLocked")
        legacy["undo"] = oldUndo
        let decoded = try JSONDecoder().decode(StudioRecord.self,from:JSONSerialization.data(withJSONObject:legacy))
        check(decoded.undo.count == 1 && decoded.undo[0].priorLocked == nil, "legacy schema 1 undo")
        s.record = durable
        s.revert()
        check(!s.book.locked.contains(key) && s.look(key) == nil, "undo auto-lock")
        s.setMode(.lock,for:key)
        s.choose(portra)
        s.apply(portra,keys:[key],batch:false)
        s.revert()
        check(s.book.locked.contains(key), "undo preserves pre-existing lock")
        s.setMode(.follow,for:key)
        s.choose(portra)
        s.apply(portra,keys:[key],batch:false)
        s.setMode(.follow,for:key)
        s.setMode(.lock,for:key)
        s.revert()
        check(s.book.locked.contains(key), "undo respects later explicit lock")
        s.setMode(.follow,for:key)
        s.choose(portra)
        var manual = reported
        manual.decode.setCustom(temperature:6100,tint:12)
        m.sessions[f.id] = LibraryFrame(id:f.id,edit:manual)
        check(!s.hasDraft(key), "manual WB invalidates even with same numbers")
        s.apply(portra,keys:[key],batch:false)
        check(s.look(key) == nil && s.record.drafts[f.id] == nil, "stale apply refused and reset")
        m.sessions[f.id] = nil
        s.reset(m.items[f.id]!)
        s.choose(portra)
        m.items[f.id]!.edit.geometry.angle = 2
        check(!s.hasDraft(key), "crop invalidates")
        s.reset(m.items[f.id]!)
        check(s.draft == nil, "changed crop not restored")
        m.items[f.id]!.edit = tri.applied(to:off)
        for all in [false,true] {
            let plan = s.outline(portra,keys:[key],all:all)
            check(plan.protected == 1 && plan.changes.isEmpty, "picked independent edit, all=\(all)")
        }
        s.setMode(.lock,for:key)
        check(s.outline(portra,keys:[key],all:true).locked == 1, "lock beats independent")
        s.setMode(.follow,for:key)
        check(s.target(key,portra) == portra, "explicit unlock follows")
        s.book.applied?[key]?.id = UUID()
        check(s.protected(key), "different frame, identical film")
        s.setMode(.follow,for:key)
        s.proof = portra
        s.ask([key],all:false)
        let accepted = s.pendingBatch!
        m.items[f.id]!.edit.geometry.angle = 1
        s.confirm(accepted)
        check(s.look(key) == tri && s.notice?.contains("重新确认") == true, "same count, new crop")
        m.items[f.id]!.edit.geometry.angle = 0
        m.items[f.id]!.edit.params.exposureCompensationEV = 2
        check(s.protected(key), "new independent edit after explicit unlock")
        m.items[f.id]!.edit = tri.applied(to:off)
        s.book.base = portra
        s.setMode(.keep,for:key)
        var shifted = portra
        shifted.exposure = 0.25
        check(s.target(key,shifted)?.exposure == 1.75, "keep local delta")
        s.setMode(.lock,for:key)
        check(s.target(key,shifted) == nil, "locked")
        s.setMode(.follow,for:key)
        s.mark(key,-1)
        check(s.outline(portra,keys:[key],all:true).count == 0, "rejected")
        s.mark(key,1)
        s.setMode(.follow,for:key)
        s.ask([key],all:false)
        let follow = s.pendingBatch!
        m.isExporting = true
        s.confirm(follow)
        check(s.notice?.contains("正在导出") == true && s.look(key) == tri, "specific export notice")
        m.isExporting = false
        m.items[f.id]!.edit.solvedEV = 0.2
        s.confirm(follow)
        check(s.look(key) == portra && !s.protected(key), "machine readback during confirmation")
        s.revert()
        check(s.look(key) == tri && !s.protected(key), "restore prior receipt")
        s.mark(key,0)
        s.book.applied = nil
        check(s.outline(portra,keys:[key],all:true).independent == [key], "unpicked protection")
        let empty = PadStudioStore(m,catalog:c,rows:(0..<300).map { _ in MacImage() })
        empty.proof = portra
        empty.ask(empty.rows.map(\.id),all:true)
        await empty.worker?.value
        check(c.calls == 0, "cancel before confirmation creates no frames")
        check(empty.pendingBatch?.count == 300 && empty.batchCount(empty.rows.map(\.id),all:true) == " 300 张", "read-only count")
        empty.pendingBatch = nil
        empty.proof = nil
        check(c.calls == 0, "cancel preview")
        let cancelled = PadStudioStore(m,catalog:c,rows:[MacImage(),MacImage()])
        cancelled.proof = portra
        let pendingKeys = cancelled.rows.map(\.id)
        cancelled.ask(pendingKeys,all:true)
        c.duringResolve = { cancelled.worker?.cancel() }
        cancelled.confirm(cancelled.pendingBatch!)
        await cancelled.worker?.value
        check(pendingKeys.allSatisfy { cancelled.look($0) == nil } && cancelled.processing == nil,
              "cancel during materialization applies nothing")
        c.duringResolve = nil
        let unavailable = PadStudioStore(m,catalog:c,rows:[MacImage(isOffline:true)])
        unavailable.proof = portra
        unavailable.ask([unavailable.current],all:true)
        check(unavailable.pendingBatch == nil && unavailable.error != nil, "offline fails closed")
        let mixed = PadStudioStore(m,catalog:c,rows:[MacImage(),shot,MacImage()])
        mixed.setMode(.follow,for:key)
        let keys = mixed.rows.map(\.id)
        mixed.proof = portra
        mixed.ask(keys,all:true)
        c.duringResolve = { m.items[f.id]!.edit.params.exposureCompensationEV = 2 }
        mixed.confirm(mixed.pendingBatch!)
        await mixed.worker?.value
        check(mixed.look(key)?.exposure == 2 && mixed.look(keys[0]) == nil, "race during adoption cancels entire batch")
        c.duringResolve = nil
        mixed.setMode(.follow,for:key)
        mixed.ask(keys,all:true)
        mixed.confirm(mixed.pendingBatch!)
        check(keys.allSatisfy { mixed.look($0) == portra }, "reconfirm updated scope")
        mixed.revert()
        check(mixed.look(key)?.exposure == 2 && mixed.look(keys[2]) == nil, "undo mixed batch")
        let fresh = PadStudioStore(m,catalog:c,rows:[MacImage(),shot,MacImage()])
        fresh.setMode(.follow,for:key)
        fresh.proof = portra
        let allKeys = fresh.rows.map(\.id)
        fresh.ask(allKeys,all:true)
        fresh.confirm(fresh.pendingBatch!)
        await fresh.worker?.value
        check(allKeys.allSatisfy { fresh.look($0) == portra }, "materialize in accepted order")
        check(fresh.record.undo.compactMap(\.key) == allKeys, "stable undo order")
        let busy = PadStudioStore(m,catalog:c,rows:[MacImage()])
        busy.proof = portra
        busy.ask([busy.current],all:true)
        c.duringResolve = { m.isExporting = true }
        busy.confirm(busy.pendingBatch!)
        await busy.worker?.value
        check(busy.look(busy.current) == nil && busy.notice?.contains("正在导出") == true, "export starts during resolve")
        print("\(checks) checks, \(failures) failures")
        if failures > 0 { exit(1) }
    }
}
