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
        // A pre-receipt work opened from disk. All three original looks differ
        // from the batch. The picked and story buttons share the same ask path.
        for scope in ["picked","story","all"] {
            let library = AppServices(), catalog = Catalog(library)
            let photos = (0..<3).map { n -> LibraryFrame in
                var old = tri
                old.exposure = Double(n + 1) / 2
                return LibraryFrame(edit:old.applied(to:off))
            }
            for photo in photos { library.items[photo.id] = photo }
            catalog.images = photos.map { MacImage(develop:.init(frameID:$0.id)) }
            let seed = PadStudioStore(library,catalog:catalog,rows:catalog.images)
            seed.record = StudioRecord()
            let ids = seed.rows.map(\.id)
            seed.book.order = ids
            check(seed.persist(), "\(scope) legacy work saved")
            let lab = PadStudioStore(library,catalog:catalog,rows:catalog.images)
            let all = scope == "all"
            lab.route = scope == "story" ? .story : .roll
            lab.proof = portra
            let bytes = try Data(contentsOf:lab.file)
            let original = ids.map { lab.look($0) }
            lab.ask(all ? lab.rows.map(\.id) : lab.book.order,all:all)
            let review = lab.pendingBatch!
            lab.pendingBatch = nil
            check(lab.book.applied == nil && review.count == 0 && review.independent == ids, "\(scope) 0 + 3 protected")

            library.items[photos[0].id]!.edit.geometry.angle = 1
            let changed = lab.outline(portra,keys:ids,all:all,snapshot:true)
            check(lab.includingIndependent(review) == nil, "\(scope) stale list cannot grant permission")
            check(changed != review, "\(scope) edit while viewing protected list must invalidate review")
            library.items[photos[0].id]!.edit = photos[0].edit

            // Request a revised plan for the reviewed scope without changing the book.
            guard let revised = lab.includingIndependent(review) else {
                check(false, "\(scope) review must produce a revised plan")
                continue
            }
            check(revised.count == 3 && revised.independent.isEmpty, "\(scope) include once expected 0 + 3 -> 3, got \(revised.count)")
            check(revised.includedOnce == Set(ids) && revised.replacements == 3, "\(scope) second confirmation count")
            let cancelled = try Data(contentsOf:lab.file)
            check(cancelled == bytes && lab.book.applied == nil && ids.map { lab.look($0) } == original,
                  "\(scope) cancel leaves works.json and original edits untouched")
            check(lab.outline(portra,keys:ids,all:all).count == 0, "\(scope) no permission leaked from review")
            lab.ask(ids,all:all)
            check(lab.pendingBatch == review, "\(scope) cancel and reopen still protects all")
            lab.pendingBatch = nil
            let again = lab.includingIndependent(review)!
            lab.notice = nil
            library.items[photos[2].id]!.edit.params.exposureCompensationEV = -2
            lab.confirm(again)
            check(lab.notice?.contains("重新确认") == true && lab.record.undo.isEmpty &&
                  lab.look(ids[2])?.exposure == -2 && lab.look(ids[0]) == original[0],
                  "\(scope) edit after second prompt rejects the entire plan")
            library.items[photos[2].id]!.edit = photos[2].edit
            check(try Data(contentsOf:lab.file) == bytes, "\(scope) stale confirmation did not write")
            lab.confirm(lab.includingIndependent(review)!)
            check(ids.allSatisfy { lab.look($0) == portra } && lab.record.undo.count == 3,
                  "\(scope) confirmed replace film and exposure for all three")
            check(ids.allSatisfy { lab.protected($0) }, "\(scope) no subsequent permission")
            let reopened = PadStudioStore(library,catalog:catalog,rows:catalog.images)
            check(reopened.outline(tri,keys:ids,all:all).protected == 3, "\(scope) next batch after restart protects all three")
            reopened.revert()
            check(ids.map { reopened.look($0) } == original && ids.allSatisfy { reopened.protected($0) },
                  "\(scope) one undo restores original films, exposures and protection")
        }
        // A mixed roll with a later individual edit, a locked frame, a cross,
        // an ordinary batch target and an unpicked individual edit.
        let group = AppServices(), roll = Catalog(group)
        let individual = tri.applied(to:off)
        let frames = [off,individual,individual,off,individual].map { LibraryFrame(edit:$0) }
        for item in frames { group.items[item.id] = item }
        roll.images = frames.map { MacImage(develop:.init(frameID:$0.id)) }
        let work = PadStudioStore(group,catalog:roll,rows:roll.images)
        work.record = StudioRecord()
        let k = work.rows.map(\.id)
        for id in k.prefix(4) { work.mark(id,1) }
        work.mark(k[2],-1)
        group.items[frames[0].id]!.edit = individual
        work.proof = portra
        work.ask(work.book.order,all:false)
        let listed = work.pendingBatch!
        check(listed.count == 1 && listed.independent == [k[0]] && listed.lockedKeys == [k[1]],
              "picked then edited stays protected by default")
        let allScope = work.outline(portra,keys:k,all:true,including:Set(k))
        check(allScope.includedOnce == [k[0], k[4]] && allScope.count == 3 && allScope.locked == 1,
              "locked and crossed never qualify even with overbroad keys")
        let subset = work.outline(portra,keys:k,all:true,including:[k[0]])
        check(subset.count == 2 && subset.independent == [k[4]], "only specific reviewed keys may join")
        work.book.order.reverse()
        check(work.includingIndependent(listed) == nil, "reorder during review requires confirmation")
        work.book.order.reverse()
        let picked = work.includingIndependent(listed)!
        check(picked.count == 2 && picked.replacements == 1, "one ordinary plus one exception")
        work.book.locked.insert(k[0])
        work.confirm(picked)
        check(work.record.undo.isEmpty && work.look(k[3]) == nil, "new lock at second prompt blocks entire batch")
        work.book.locked.remove(k[0])
        work.confirm(picked)
        check(work.look(k[0]) == portra && work.look(k[3]) == portra &&
              [1,2,4].allSatisfy { work.look(k[$0]) == tri }, "no writes to locked, crossed or out-of-scope edits")
        check(work.protected(k[0]) && !work.protected(k[3]), "only ordinary rows gain batch receipts")
        work.revert()
        check(work.look(k[0]) == tri && work.look(k[3]) == nil && work.protected(k[0]), "mixed undo restores both rows")
        work.proof = portra
        work.ask(k,all:true)
        let full = work.includingIndependent(work.pendingBatch!)!
        work.confirm(full)
        check(work.look(k[4]) == portra && work.look(k[1]) == tri && work.look(k[2]) == tri &&
              work.book.locked.contains(k[1]) && work.book.rejected.contains(k[2]), "full roll still skips locked and crossed")
        work.revert()

        // Keep the exception through asynchronous frame creation, but revalidate
        // edits after suspension before writing any recipe.
        let deferred = PadStudioStore(group,catalog:roll,rows:[roll.images[0],MacImage()])
        deferred.proof = portra
        deferred.ask(deferred.rows.map(\.id),all:true)
        let withNew = deferred.includingIndependent(deferred.pendingBatch!)!
        deferred.confirm(withNew)
        await deferred.worker?.value
        check(deferred.rows.allSatisfy { deferred.look($0.id) == portra } && deferred.protected(k[0]),
              "one-time scope survives frame materialization")
        deferred.revert()
        let race = PadStudioStore(group,catalog:roll,rows:[roll.images[0],MacImage()])
        race.proof = portra
        race.ask(race.rows.map(\.id),all:true)
        let interrupted = race.includingIndependent(race.pendingBatch!)!
        roll.duringResolve = { group.items[frames[0].id]!.edit.geometry.angle = 3 }
        race.confirm(interrupted)
        await race.worker?.value
        check(race.look(k[0]) == tri && race.look(race.rows[1].id) == nil && race.record.undo.isEmpty,
              "edit while resolving cancels one-time batch")
        print("\(checks) checks, \(failures) failures")
        if failures > 0 { exit(1) }
    }
}
