#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation
import SwiftUI

// Store only the variables the photographer can transfer. A print must never
// carry its source's crop, RAW decode, local masks, frame seed or metering solution.
struct StudioLook: Codable, Equatable, Sendable {
    var film: String
    var paper: String
    var scan: Bool
    var digital: Bool
    var exposure: Double
    var light: Double
    var yellow: Double
    var magenta: Double
    var chemistry: PrintChemistry
    var grain: Bool
    var halo: Bool

    init(_ p: FilmParams) {
        film = p.filmStock
        paper = p.printStock
        scan = p.scanFilm
        digital = p.digitalIntermediate
        exposure = p.exposureCompensationEV
        light = p.printBrightnessStops
        yellow = p.yFilterShift
        magenta = p.mFilterShift
        chemistry = p.printChemistry
        grain = p.grainActive
        halo = p.halationActive
    }

    var stock: Stock? { StockCatalog.shared.stock(film) }
    var name: String { stock?.shortName ?? film }
    var prints: Bool { !scan && !digital && stock?.isPositive != true }
    var paperName: String {
        if digital { return "数字中间片" }
        if !prints { return "直扫" }
        return StockCatalog.shared.stock(paper)?.shortName ?? paper
    }
    var label: String { name + " · " + paperName }
    var value: Double { prints ? light : exposure }
    var summary: String {
        var items = [label]
        if abs(value) > 0.001 { items.append(String(format: "%+.2f 档", value)) }
        if prints && chemistry.contrast != 1 { items.append(String(format: "反差 %.2f", chemistry.contrast)) }
        if prints && (yellow != 0 || magenta != 0) { items.append(String(format: "Y%+.2f M%+.2f", yellow,magenta)) }
        if !grain { items.append("无颗粒") }
        if !halo { items.append("无光晕") }
        return items.joined(separator: "  ")
    }
    func loaded(_ id: String) -> Self {
        var next = self
        var p = FrameEdit.default.params
        p.load(film: id)
        next.film = id
        next.paper = p.printStock
        next.digital = false
        next.scan = p.scanFilm
        return next
    }
    func applied(to base: FrameEdit) -> FrameEdit {
        var e = base
        e.setAppliesFilm(true)
        e.params.load(film: film)
        if prints { e.params.print(on: paper) }
        else if StockCatalog.shared.canPrint(film:film,on:paper) { e.params.printStock = paper }
        e.params.digitalIntermediate = digital
        e.params.scanFilm = scan || stock?.isPositive == true
        e.params.exposureCompensationEV = exposure
        e.params.printBrightnessStops = light
        e.params.yFilterShift = yellow
        e.params.mFilterShift = magenta
        e.params.printChemistry = chemistry
        e.params.grainActive = grain
        e.params.halationActive = halo
        return e
    }

    func shifted(from base: Self, keeping local: Self) -> Self {
        var q = self
        q.exposure = min(8,max(-8,exposure + local.exposure - base.exposure))
        if prints && base.prints && local.prints {
            q.light = min(3,max(-3,light + local.light - base.light))
            q.yellow = min(1,max(-1,yellow + local.yellow - base.yellow))
            q.magenta = min(1,max(-1,magenta + local.magenta - base.magenta))
            q.chemistry.contrast = min(2,max(0.5,chemistry.contrast + local.chemistry.contrast - base.chemistry.contrast))
        }
        return q
    }
}

enum StudioDial: String, CaseIterable {
    case stock = "胶片", paper = "相纸", light = "光", colour = "色"
}
struct StudioChoice {
    var label: String
    var look: StudioLook?
    var original = false
    init(_ label: String, _ look: StudioLook? = nil, original: Bool = false) {
        self.label = label; self.look = look; self.original = original
    }
}

enum StudioRing {
    static let colour = ["fujifilm_xtra_400","fujifilm_superia_100","fujifilm_superia_reala","kodak_portra_400","kodak_gold_200","cinestill_800t","fujifilm_astia_100f","fujifilm_provia_100f","kodak_kodachrome_64"]
    static let silver = ["fujifilm_neopan_acros_100_ii","kodak_tmax_100","ilford_ortho_plus_80","ilford_fp4_plus_125","kodak_tri_x_400","ilford_hp5_plus_400","ilford_pan_f_plus_50","ilford_delta_3200","kodak_tmax_p3200"]
    static let directions: [(Double,Double)] = [(-1,1),(0,1),(1,1),(-1,0),(0,0),(1,0),(-1,-1),(0,-1),(1,-1)]
    static func choices(_ current: StudioLook?, base: StudioLook, dial: StudioDial, mono: Bool, step: Int) -> [StudioChoice] {
        let q = current ?? base
        let shelf = StockCatalog.shared
        if dial == .stock {
            let films = shelf.films.filter { $0.isMonochrome == mono }
            let start = mono ? silver : colour
            guard let current, current.stock?.isMonochrome == mono, let origin = PadStockMap.point[current.film] else {
                var ids = start.filter { shelf.stock($0) != nil }
                for film in films where ids.count < 9 && !ids.contains(film.id) { ids.append(film.id) }
                return ids.prefix(9).map { let x = q.loaded($0); return .init(x.name,x) }
            }
            // Anchor on the chosen stock, allocate the four main axes first.
            var result = Array(repeating: StudioChoice("已到边界"),count: 9)
            result[4] = .init(q.name,q)
            var seen: Set<String> = [q.film], groups: Set<String> = []
            let radius = [0.48,1.05,1.9][step]
            for i in [3,5,1,7,0,2,6,8] {
                let (dx,dy) = directions[i], length = hypot(dx,dy)
                var best: (String,String,Double)?
                for s in films where !seen.contains(s.id) {
                    guard let (x,y,g) = PadStockMap.point[s.id] else { continue }
                    let a = x-origin.0, b = y-origin.1
                    let along = (dx*a+dy*b)/length, off = abs(dx*b-dy*a)/length
                    guard along > radius*0.16, off < along*1.1 + 0.12 else { continue }
                    let distance = hypot(along-radius,off)
                    let rank = distance + (groups.contains(g) ? 0.45 : 0) + (step > 0 && g == origin.2 ? 0.4 : 0)
                    if rank < (best?.2 ?? .infinity) { best = (s.id,g,rank) }
                }
                if let (id,group,_) = best {
                    seen.insert(id); groups.insert(group)
                    let next = q.loaded(id)
                    result[i] = .init(next.name + (group == origin.2 ? " · 近似" : ""),next)
                }
            }
            return result
        }
        if dial == .paper {
            let papers = shelf.papers.filter { shelf.canPrint(film: q.film,on: $0.id) && $0.id != q.paper }
            var options = papers.map { p -> StudioChoice in
                var x = q; x.scan = false; x.digital = false; x.paper = p.id
                return .init(p.shortName,x)
            }
            options.append(.init("原片",nil,original:true))
            options.insert(.init(q.paperName,q),at:min(4,options.count))
            return options
        }
        return directions.enumerated().map { index,d in
            var next = q
            let tick = [1.0/6,1.0/3,2.0/3][step]
            if dial == .light && !q.prints {
                next.exposure = min(8,max(-8,q.exposure + Double(index-4)*tick))
                return .init(String(format:"曝光 %+.2f",next.exposure),next)
            }
            if dial == .light {
                next.light = min(3,max(-3,q.light+d.1*tick))
                next.chemistry.contrast = min(2,max(0.5,q.chemistry.contrast+d.0*[0.06,0.12,0.24][step]))
                return .init(String(format:"%+.2f 档  ·  反差 %.2f",next.light,next.chemistry.contrast),next)
            }
            let n = [0.0625,0.125,0.25][step]
            next.yellow = min(1,max(-1,q.yellow-d.0*n))
            next.magenta = min(1,max(-1,q.magenta+d.1*n))
            let title = [d.0 == 0 ? "" : d.0 < 0 ? "偏冷" : "偏暖", d.1 == 0 ? "" : d.1 > 0 ? "偏绿" : "偏品红"].joined()
            return .init(index == 4 ? "当前" : title,next)
        }
    }
}

enum StudioLayout: String, Codable, CaseIterable {
    case full = "跨页", pair = "对开", white = "留白", trio = "一大两小"
    var slots: Int { self == .trio ? 3 : self == .pair ? 2 : 1 }
}
struct StudioBook: Identifiable, Codable {
    var id = UUID()
    var name = "未命名作品"
    var order: [String] = []
    var rejected: Set<String> = []
    var locked: Set<String> = []
    var adjusted: Set<String> = []
    var base: StudioLook?
    // Ownership is per photo and version. An identical recipe alone never grants overwrite rights.
    var applied: [String:StudioReceipt]?
    var layouts: [String:StudioLayout] = [:]
    func protects(_ key: String, id: UUID, look: StudioLook) -> Bool {
        if adjusted.contains(key), base != nil { return false }
        return applied?[key] != StudioReceipt(id:id,look:look)
    }
    mutating func mark(_ key: String, _ value: Int) {
        if value == 1 {
            if !order.contains(key) { order.append(key) }
        } else { order.removeAll { $0 == key } }
        if value < 0 { rejected.insert(key) } else { rejected.remove(key) }
    }
    mutating func move(_ key: String, to index: Int) {
        guard let i = order.firstIndex(of:key), order.indices.contains(index), i != index else { return }
        order.remove(at:i); order.insert(key,at:index)
    }
}
struct StudioVersion: Identifiable, Codable {
    var id = UUID()
    var book: StudioBook
    var index: Int
    var date = Date()
    var files: [String]
    var looks: [StudioLook?]
    var build: String
    var engine: String?
    var sizes: [String]?
}
struct StudioPreset: Identifiable, Codable {
    var id = UUID()
    var name: String
    var look: StudioLook
}
struct StudioReceipt: Codable, Equatable {
    var id: UUID
    var look: StudioLook
}
// Single-frame proofs use the same definition of an edit as history reconciliation.
// Keep the full source in works.json so older builds and unmodified drafts still load.
struct StudioSource: Equatable {
    let edit: FrameEdit
    var frameID: UUID? = nil
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.frameID == rhs.frameID && DevelopRevision(edit:lhs.edit,pair:nil,sourceDecodes:[:])
            .isSameEdit(as:DevelopRevision(edit:rhs.edit,pair:nil,sourceDecodes:[:]))
    }
}

struct StudioDraft: Codable {
    let source: FrameEdit
    let trial: StudioLook
}
struct StudioPlan: Equatable {
    var keys: [String]
    var all: Bool
    var look: StudioLook
    var bookID: UUID
    var changes: [StudioUndo] = []
    var pending: [String] = []
    var lockedKeys: [String] = []
    var independent: [String] = []
    // This permission lives only in the confirmation dialog, never in the book.
    var includedOnce: Set<String> = []
    var replacements: Int {
        changes.filter { row in row.key.map { includedOnce.contains($0) } == true }.count
    }
    var unavailable: [String] = []
    var sources: [String:StudioSource] = [:]
    var locked: Int { lockedKeys.count }
    var protected: Int { independent.count }
    var count: Int { changes.count + pending.count }
    var unchanged = 0
}
/// Until library.json is durable, keep the old book and its undo metadata.
/// Recovery compares the actual per-frame results and never replays an edit.
struct StudioWrite: Codable {
    let bookID: UUID
    let rows: [StudioUndo]
    let value: StudioLook?
    let batch: Bool
    var reversing: Bool { value == nil }
}

struct StudioRecord: Codable {
    var writing: StudioWrite?
    var schema = 1
    var books = [StudioBook()]
    var active = 0
    var frames: [String:UUID] = [:]
    var names: [String:String] = [:]
    var saved: [StudioPreset] = []
    var recent: [String] = []
    var versions: [StudioVersion] = []
    var candidates: [StudioLook] = []
    var undo: [StudioUndo] = []
    var priorBase: StudioLook?
    var undoBook: UUID?
    var previousReceipts: [String:StudioReceipt]?
    var drafts: [UUID:StudioDraft] = [:]
    init() {}
    private enum CodingKeys: String,CodingKey {
        case schema, books, active, frames, names, saved, recent, versions, candidates, undo, priorBase, undoBook, previousReceipts, drafts, writing
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        writing = try c.decodeIfPresent(StudioWrite.self,forKey:.writing)
        schema = try c.decode(Int.self,forKey:.schema)
        books = try c.decode([StudioBook].self,forKey:.books)
        active = try c.decode(Int.self,forKey:.active)
        frames = try c.decode([String:UUID].self,forKey:.frames)
        names = try c.decode([String:String].self,forKey:.names)
        saved = try c.decode([StudioPreset].self,forKey:.saved)
        recent = try c.decode([String].self,forKey:.recent)
        versions = try c.decode([StudioVersion].self,forKey:.versions)
        candidates = try c.decode([StudioLook].self,forKey:.candidates)
        undo = try c.decode([StudioUndo].self,forKey:.undo)
        priorBase = try c.decodeIfPresent(StudioLook.self,forKey:.priorBase)
        undoBook = try c.decodeIfPresent(UUID.self,forKey:.undoBook)
        previousReceipts = try c.decodeIfPresent([String:StudioReceipt].self,forKey:.previousReceipts)
        drafts = try c.decodeIfPresent([UUID:StudioDraft].self,forKey:.drafts) ?? [:]
    }
}
struct StudioUndo: Codable, Equatable {
    var key: String? = nil
    var id: UUID
    var before: StudioLook
    var enabled: Bool
    var expected: StudioLook
    var expectedEnabled: Bool
    // Nil for legacy undo records and when this action didn't own the lock.
    var priorLocked: Bool? = nil
}
#endif
