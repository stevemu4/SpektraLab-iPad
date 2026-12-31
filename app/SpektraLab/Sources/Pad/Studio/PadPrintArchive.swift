#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation

/// Only immediate UUID directories belong to the printer. Never derive a path
/// to remove from a book title, snapshot field, file list or library identifier.
struct StudioPrintArchive {
    let root: URL
    private let fm = FileManager.default
    private var index: URL { root.appendingPathComponent("works.json") }
    private var corrupt: CocoaError { CocoaError(.fileReadCorruptFile) }

    struct Job: Identifiable {
        let id: UUID
        let item: StudioPrint?
        let remaining: Int
        var title: String {
            if let v = item?.edition { return "\(v.book.name) · 第 \(v.index) 版" }
            return "快照无法读取 · \(id.uuidString.prefix(8))"
        }
    }

    private func kind(_ url: URL) throws -> FileAttributeType? {
        do { return try fm.attributesOfItem(atPath:url.path)[.type] as? FileAttributeType }
        catch CocoaError.fileReadNoSuchFile { return nil }
        catch CocoaError.fileNoSuchFile { return nil }
    }

    func prepare() throws {
        if try kind(root) == nil { try fm.createDirectory(at:root,withIntermediateDirectories:true) }
        guard try kind(root) == .typeDirectory else { throw corrupt }
    }

    private func folders() throws -> [URL] {
        guard try kind(root) != nil else { return [] }
        guard try kind(root) == .typeDirectory else { throw corrupt }
        return try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil,options:.skipsHiddenFiles).filter {
            UUID(uuidString:$0.lastPathComponent)?.uuidString == $0.lastPathComponent &&
                (try? kind($0)) == .typeDirectory
        }
    }

    private func directory(_ id: UUID) throws -> URL {
        let dir = root.appendingPathComponent(id.uuidString,isDirectory:true)
        guard try kind(root) == .typeDirectory, try kind(dir) == .typeDirectory else { throw corrupt }
        return dir
    }

    private func read<T:Decodable>(_ type:T.Type, _ url:URL) throws -> T {
        guard try kind(url) == .typeRegular else { throw corrupt }
        return try JSONDecoder().decode(type,from:Data(contentsOf:url))
    }

    // Sparse file numbers are intentional: a missing original can be omitted
    // without renaming later checkpoints or changing their source frame.
    private func validate(_ v:StudioVersion, id:UUID, in dir:URL) throws {
        guard v.id == id, v.index > 0, v.index < Int.max, !v.files.isEmpty,
              v.files.count == v.book.order.count, Set(v.book.order).count == v.files.count else { throw corrupt }
        var previous = 0
        for name in v.files {
            guard let number = printNumber(name), number > previous,
                  try kind(dir.appendingPathComponent(name)) == .typeRegular else { throw corrupt }
            previous = number
        }
        for name in ["Contact.jpg","Still.pdf"] {
            if let type = try kind(dir.appendingPathComponent(name)), type != .typeRegular { throw corrupt }
        }
    }

    private func decodedIndex(_ bytes:Data) -> StudioRecord? {
        guard let r = try? JSONDecoder().decode(StudioRecord.self,from:bytes),
              r.schema == 1, r.books.indices.contains(r.active), r.candidates.count <= 4,
              Set(r.books.map(\.id)).count == r.books.count,
              r.books.allSatisfy({ Set($0.order).count == $0.order.count }) else { return nil }
        return r
    }

    /// The catalog has no persistent library ID. Accept the identical library
    /// or one sharing frame UUIDs after imports/edits. Never search outside
    /// this library's backups or restore its library.json from a Studio action.
    private func backupIndex() -> StudioRecord? {
        struct Shelf:Decodable {
            struct Entry:Decodable { let id:UUID }
            let frames:[Entry]
        }
        let library = ImportService.root
        let live = library.appendingPathComponent("library.json")
        let backups = library.appendingPathComponent("Backups")
        guard root.standardizedFileURL.path == library.appendingPathComponent("StillStudio").standardizedFileURL.path,
              (try? kind(backups)) == .typeDirectory, (try? kind(live)) == .typeRegular,
              let liveHash = try? EditArchive.digest(live) else { return nil }
        var ids: Set<UUID>?
        for url in EditArchive.verifiedWorks(library) {
            let studio = url.deletingLastPathComponent(), dir = studio.deletingLastPathComponent()
            let receiptURL = dir.appendingPathComponent("Receipt.json")
            guard dir.deletingLastPathComponent().standardizedFileURL.path == backups.standardizedFileURL.path,
                  (try? kind(dir)) == .typeDirectory, (try? kind(studio)) == .typeDirectory,
                  (try? kind(url)) == .typeRegular,
                  let receipt = try? read(EditArchive.Receipt.self,receiptURL),
                  let hash = receipt.hashes["library.json"],
                  let bytes = try? Data(contentsOf:url), var record = decodedIndex(bytes) else { continue }
            if liveHash != hash {
                let older = dir.appendingPathComponent("library.json")
                if ids == nil {
                    guard let shelf = try? read(Shelf.self,live) else { continue }
                    ids = Set(shelf.frames.map(\.id))
                }
                guard let ids, (try? kind(older)) == .typeRegular, (try? EditArchive.digest(older)) == hash,
                      let shelf = try? read(Shelf.self,older),
                      shelf.frames.contains(where:{ ids.contains($0.id) }) else { continue }
            }
            // Recovery restores work, never authority to replay or undo old
            // changes against a newer library.
            record.writing = nil
            record.undo = []; record.undoBook = nil
            record.previousReceipts = nil; record.priorBase = nil
            for i in record.books.indices { record.books[i].applied = nil }
            return record
        }
        return nil
    }

    /// Keep a byte-for-byte copy before replacing a malformed index. Unknown
    /// schemas and I/O errors must never be treated as an empty writable store.
    func load() throws -> (record:StudioRecord, warning:String?) {
        let directories = try folders()
        var record = StudioRecord()
        var damaged = false
        var original: Data?
        let exists = try kind(index) != nil
        if exists {
            guard try kind(index) == .typeRegular else { throw corrupt }
            let data = try Data(contentsOf:index)
            original = data
            if let r = decodedIndex(data) {
                record = r
            } else {
                if let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                   let schema = json["schema"] as? Int, schema != 1 {
                    throw StudioIssue.reason("作品索引来自另一版本。")
                }
                damaged = true
            }
        }

        var fromBackup = false
        if damaged || !exists, let saved = backupIndex() {
            record = saved
            fromBackup = true
        }

        // A restored daily backup may predate a completed print or its deletion.
        // Discover unlisted editions too. Pending alone never means completed.
        var seen = Set<UUID>()
        let previous = record.versions.count
        record.versions = record.versions.filter { version in
            guard let dir = try? directory(version.id),
                  (try? validate(version,id:version.id,in:dir)) != nil else { return false }
            return seen.insert(version.id).inserted
        }
        let removed = previous - record.versions.count
        var recovered = [StudioVersion]()
        for dir in directories {
            guard let id = UUID(uuidString:dir.lastPathComponent), !seen.contains(id),
                  (try? kind(dir.appendingPathComponent("Pending")) == nil) == true,
                  let v = try? read(StudioVersion.self,dir.appendingPathComponent("Edition.json")),
                  (try? validate(v,id:id,in:dir)) != nil else { continue }
            recovered.append(v)
        }
        if fromBackup || damaged || !recovered.isEmpty || removed > 0 {
            try prepare()
            if let original, damaged || removed > 0 {
                try original.write(to:root.appendingPathComponent("works-corrupt-\(UUID().uuidString).json"),
                                  options:.withoutOverwriting)
            }
            record.versions += recovered
            record.versions.sort { $0.date == $1.date ? $0.index < $1.index : $0.date < $1.date }
            try JSONEncoder().encode(record).write(to:index,options:.atomic)
        }
        if fromBackup {
            let status = damaged ? "损坏的原文件已另存。" : ""
            return (record,"已从编辑备份恢复作品索引，并核对了 \(record.versions.count) 个定影版本。\(status)备份后的草稿更改可能缺失。")
        }
        if damaged {
            return (record,"作品索引已损坏，原文件已另存。未找到可用的作品备份，已从文件夹找回 \(recovered.count) 个定影版本。")
        }
        if !exists && !recovered.isEmpty { return (record,"已从文件夹找回 \(recovered.count) 个定影版本。") }
        if removed > 0 { return (record,"部分定影版本的文件缺失或无法读取，请检查作品备份。") }
        return (record,nil)
    }

    func pending(_ id:UUID) throws -> StudioPrint {
        let dir = try directory(id)
        guard try kind(dir.appendingPathComponent("Pending")) == .typeRegular else { throw corrupt }
        var item = try read(StudioPrint.self,dir.appendingPathComponent("Edits.json"))
        if item.edition.looks.isEmpty {
            item.edition.looks = item.frames.map { $0.edit.appliesFilm ? StudioLook($0.edit.params) : nil }
        }
        let v = item.edition, keys = v.book.order
        guard v.id == id, v.index > 0, v.index < Int.max, !keys.isEmpty, Set(keys).count == keys.count,
              v.files.isEmpty, keys.count == item.frames.count, v.looks.count == keys.count else { throw corrupt }
        for (name,hash) in item.assets {
            let parts = name.components(separatedBy:"/")
            let mask = parts.count == 3 && parts[0] == "Masks" && UUID(uuidString:parts[1]) != nil && validMask(parts[2])
            let mark = parts.count == 2 && parts[0] == "Watermarks" && validWatermark(parts[1])
            guard (mask || mark) && EditArchive.allowed(name) else { throw corrupt }
            var url = dir
            var target = root.deletingLastPathComponent()
            for part in parts.dropLast() {
                url.appendPathComponent(part)
                target.appendPathComponent(part)
                guard try kind(url) == .typeDirectory else { throw corrupt }
                if let type = try kind(target), type != .typeDirectory { throw corrupt }
            }
            let source = dir.appendingPathComponent(name)
            guard try kind(source) == .typeRegular, try EditArchive.digest(source) == hash else { throw corrupt }
            if let type = try kind(root.deletingLastPathComponent().appendingPathComponent(name)), type != .typeRegular {
                throw corrupt
            }
        }
        for name in keys.indices.map(StudioPrint.name) + ["Contact.jpg","Still.pdf","Edition.json",".printing.jpg"] {
            if let type = try kind(dir.appendingPathComponent(name)), type != .typeRegular { throw corrupt }
        }
        return item
    }

    func jobs(excluding versions:[StudioVersion]) throws -> [Job] {
        let complete = Set(versions.map(\.id))
        return try folders().compactMap { dir -> Job? in
            guard let id = UUID(uuidString:dir.lastPathComponent), !complete.contains(id),
                  (try? kind(dir.appendingPathComponent("Pending"))) == .typeRegular else { return nil }
            guard let item = try? pending(id) else { return Job(id:id,item:nil,remaining:0) }
            let remaining = item.frames.indices.filter {
                !fm.fileExists(atPath:dir.appendingPathComponent(StudioPrint.name($0)).path)
            }.count
            return Job(id:id,item:item,remaining:remaining)
        }.sorted { ($0.item?.edition.date ?? .distantPast) > ($1.item?.edition.date ?? .distantPast) }
    }

    // Do not recursively erase an unrelated file that happened to be placed
    // beside a print. This check is independent of the (possibly broken) JSON.
    private func checkContents(_ dir:URL) throws {
        for entry in try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil) {
            let name = entry.lastPathComponent
            switch name {
            case "Masks","Watermarks":
                guard try kind(entry) == .typeDirectory else { throw corrupt }
                for child in try fm.contentsOfDirectory(at:entry,includingPropertiesForKeys:nil) {
                    if name == "Watermarks" {
                        guard validWatermark(child.lastPathComponent), try kind(child) == .typeRegular else { throw corrupt }
                    } else {
                        guard UUID(uuidString:child.lastPathComponent) != nil,
                              try kind(child) == .typeDirectory else { throw corrupt }
                        for file in try fm.contentsOfDirectory(at:child,includingPropertiesForKeys:nil) {
                            guard validMask(file.lastPathComponent), try kind(file) == .typeRegular else { throw corrupt }
                        }
                    }
                }
            default:
                let known = ["Pending","Edits.json","Edition.json","Contact.jpg","Still.pdf",".printing.jpg",".DS_Store"]
                guard known.contains(name) || printNumber(name) != nil, try kind(entry) == .typeRegular else { throw corrupt }
            }
        }
    }

    private func printNumber(_ name:String) -> Int? {
        guard let n = Int(name.dropLast(4)), n > 0, n <= Int(Int32.max), name == StudioPrint.name(n-1) else { return nil }
        return n
    }

    private func validMask(_ name:String) -> Bool {
        name.hasSuffix(".spkmask") && FoundMaskFiles.isAsset(String(name.dropLast(8)))
    }

    private func validWatermark(_ name:String) -> Bool {
        name.hasSuffix(".png") && UUID(uuidString:String(name.dropLast(4))) != nil
    }

    func deletePending(_ id:UUID, excluding versions:[StudioVersion]) throws {
        let dir = try directory(id)
        guard !versions.contains(where:{ $0.id == id }),
              try kind(dir.appendingPathComponent("Pending")) == .typeRegular else { throw corrupt }
        try checkContents(dir)
        // Binding can finish before works.json is updated. Remove its recovery
        // metadata first so a partial directory deletion cannot revive this print.
        let edition = dir.appendingPathComponent("Edition.json")
        if let type = try kind(edition) {
            guard type == .typeRegular else { throw corrupt }
            try fm.removeItem(at:edition)
        }
        try fm.removeItem(at:dir)
    }

    func deleteVersion(_ version:StudioVersion) throws {
        let dir = try directory(version.id)
        let disk = try read(StudioVersion.self,dir.appendingPathComponent("Edition.json"))
        guard disk.book.id == version.book.id, disk.files == version.files, disk.index == version.index else { throw corrupt }
        try validate(disk,id:version.id,in:dir)
        try checkContents(dir)
        try fm.removeItem(at:dir)
    }
}
#endif
