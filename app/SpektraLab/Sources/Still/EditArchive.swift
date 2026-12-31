import Foundation
import CryptoKit

/// One immutable folder per day. Mark the folder complete only after every file can be read back.
/// Never copy originals, working copies or previews into an edit backup.
enum EditArchive {
    static let names = ["layers.json","watermarks.json","doubles.json","variants.json","library.json"]
    static let worksPath = "StillStudio/works.json"
    struct Receipt: Codable {
        var date: Date
        var hashes: [String:String]
    }
    static func stamp(_ now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let d = calendar.dateComponents([.year,.month,.day], from: now)
        return String(format:"%04d-%02d-%02d",d.year!,d.month!,d.day!)
    }
    static func items(_ root: URL) -> [URL] {
        let entries = (try? FileManager.default.contentsOfDirectory(at:root.appendingPathComponent("Backups"),
                        includingPropertiesForKeys:nil, options:.skipsHiddenFiles)) ?? []
        return entries.filter { $0.lastPathComponent.prefix(10).count == 10 &&
            FileManager.default.fileExists(atPath:$0.appendingPathComponent("Receipt.json").path) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    static func verifiedItems(_ root: URL) -> [URL] {
        items(root).filter { (try? validate($0)) != nil }
    }
    static func digest(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var sha = SHA256()
        while let data = try file.read(upToCount: 1 << 20), !data.isEmpty { sha.update(data:data) }
        return sha.finalize().map { String(format:"%02x",$0) }.joined()
    }
    static func allowed(_ name: String) -> Bool {
        let parts = name.components(separatedBy: "/")
        return names.contains(name) || (["Watermarks","Masks"].contains(parts.first ?? "") &&
            !parts.contains(where:{ $0 == "." || $0 == ".." || $0.isEmpty }) &&
            (name.hasSuffix(".png") || name.hasSuffix(".spkmask")))
    }
    static func validate(_ url: URL) throws -> Receipt {
        let receipt = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf:url.appendingPathComponent("Receipt.json")))
        guard receipt.hashes["library.json"] != nil else { throw CocoaError(.fileReadCorruptFile) }
        for (name,hash) in receipt.hashes {
            guard (allowed(name) || name == worksPath), try digest(url.appendingPathComponent(name)) == hash else { throw CocoaError(.fileReadCorruptFile) }
        }
        return receipt
    }
    @discardableResult static func keep(_ root: URL, beforeRestore: Bool = false, now: Date = Date(), preserving: URL? = nil) throws -> URL? {
        let fm = FileManager.default
        try recover(root)
        let day = stamp(now)
        let parent = root.appendingPathComponent("Backups",isDirectory:true)
        let target = parent.appendingPathComponent(beforeRestore ? day+"-before-"+String(Int(now.timeIntervalSince1970))+"-"+UUID().uuidString : day)
        if !beforeRestore, fm.fileExists(atPath:target.appendingPathComponent("Receipt.json").path) { return target }
        guard fm.fileExists(atPath:root.appendingPathComponent("library.json").path) else {
            if beforeRestore { throw CocoaError(.fileReadNoSuchFile) }
            return nil
        }
        let temp = parent.appendingPathComponent(".stage-"+UUID().uuidString)
        try fm.createDirectory(at:temp,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:temp) }
        var receipt = Receipt(date:now,hashes:[:])
        func keepFile(_ file: URL, _ name: String) throws {
            guard (allowed(name) || name == worksPath), try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true
            else { throw CocoaError(.fileReadCorruptFile) }
            let copy = temp.appendingPathComponent(name)
            try fm.createDirectory(at:copy.deletingLastPathComponent(),withIntermediateDirectories:true)
            try fm.copyItem(at:file,to:copy)
            receipt.hashes[name] = try digest(copy)
        }
        for name in names {
            let file = root.appendingPathComponent(name)
            if fm.fileExists(atPath:file.path) {
                _ = try JSONSerialization.jsonObject(with: Data(contentsOf:file))
                try keepFile(file,name)
            }
        }
        // An optional, separately owned index. Preserve its bytes even if this build
        // cannot decode them. Only Studio may decide whether an index is usable.
        let works = root.appendingPathComponent(worksPath)
        if fm.fileExists(atPath:works.path) {
            guard try works.deletingLastPathComponent().resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true
            else { throw CocoaError(.fileReadCorruptFile) }
            try keepFile(works, worksPath)
        }
        for dir in ["Masks","Watermarks"] {
            let base = root.appendingPathComponent(dir)
            guard fm.fileExists(atPath:base.path) else { continue }
            for name in try fm.subpathsOfDirectory(atPath:base.path) where allowed(dir+"/"+name) {
                try keepFile(base.appendingPathComponent(name),dir+"/"+name)
            }
        }
        try JSONEncoder().encode(receipt).write(to:temp.appendingPathComponent("Receipt.json"),options:.atomic)
        _ = try validate(temp)
        try fm.moveItem(at:temp,to:target)
        // A pre-restore safety copy is not the day's automatic backup.
        let files = items(root)
        let daily = files.filter { $0.lastPathComponent.count == 10 }
        let safety = files.filter { $0.lastPathComponent.contains("-before-") }
            .sorted { a,b in
                let pins = [target.lastPathComponent,preserving?.lastPathComponent]
                let first = pins.contains(a.lastPathComponent), second = pins.contains(b.lastPathComponent)
                return first == second ? a.lastPathComponent > b.lastPathComponent : first
            }
        for old in Array(daily.dropFirst(7)) + Array(safety.dropFirst(7)) where old.lastPathComponent != target.lastPathComponent && old.lastPathComponent != preserving?.lastPathComponent {
            try? fm.removeItem(at:old)
        }
        return target
    }
    static func recoverAssets(_ backup: URL, to root: URL, receipt: Receipt) throws {
        for name in receipt.hashes.keys where allowed(name) && !names.contains(name) {
            let target = root.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath:target.path) { continue }
            try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
            try FileManager.default.copyItem(at:backup.appendingPathComponent(name),to:target)
        }
    }
}

extension EditArchive {
    /// Newest first. Check the index against its receipt independently of unrelated
    /// assets. Caller must decode and validate StudioRecord before proposing recovery.
    static func verifiedWorks(_ root: URL) -> [URL] {
        items(root).compactMap { folder -> (Date,URL)? in
            let index = folder.appendingPathComponent(worksPath)
            guard let data = try? Data(contentsOf:folder.appendingPathComponent("Receipt.json")),
                  let receipt = try? JSONDecoder().decode(Receipt.self,from:data),
                  let hash = receipt.hashes[worksPath], (try? digest(index)) == hash,
                  let bytes = try? Data(contentsOf:index),
                  (try? JSONSerialization.jsonObject(with:bytes)) is [String:Any] else { return nil }
            return (receipt.date,index)
        }.sorted { $0.0 > $1.0 }.map { $0.1 }
    }

    struct Summary: Sendable {
        let url: URL
        let date: Date
        let count: Int?
    }
    static func summaries(_ root: URL) -> [Summary] {
        struct Item: Decodable { let id: UUID }
        struct Shelf: Decodable { let frames: [Item] }
        func count(_ folder: URL, _ receipt: Receipt) throws -> Int {
            var ids = Set<UUID>()
            for name in ["library.json","doubles.json","variants.json"] where receipt.hashes[name] != nil {
                let data = try Data(contentsOf:folder.appendingPathComponent(name))
                ids.formUnion(try JSONDecoder().decode(Shelf.self,from:data).frames.map(\.id))
            }
            return ids.count
        }
        return items(root).compactMap { folder in
            guard let receipt = try? validate(folder) else { return nil }
            return Summary(url:folder,date:receipt.date,count:try? count(folder,receipt))
        }.sorted { $0.date > $1.date }
    }
}

extension EditArchive {
    // All callers on a live library use LibraryPersistence.writer. The manifest is
    // installed before the first rename. Unlinking it commits the entire generation.
    // Until then an interrupted rollback can be repeated, including on first save.
    private static let journal = ".still-library-save"
    private static let marker = "Rollback.json"
    private struct Entry: Codable {
        let name: String
        let existed: Bool
    }

    static func recover(_ root: URL) throws {
        let fm = FileManager.default
        let stage = root.appendingPathComponent(journal,isDirectory:true)
        guard fm.fileExists(atPath:stage.path) else { return }
        let info = try stage.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw CocoaError(.fileReadCorruptFile) }
        let contents = try fm.contentsOfDirectory(atPath:stage.path)
        if contents.contains(marker) {
            let manifest = stage.appendingPathComponent(marker)
            let entries = try JSONDecoder().decode([Entry].self,from:Data(contentsOf:manifest))
            guard !entries.isEmpty, Set(entries.map(\.name)).count == entries.count,
                  entries.allSatisfy({ names.contains($0.name) }) else { throw CocoaError(.fileReadCorruptFile) }
            for entry in entries.reversed() where !contents.contains("new-" + entry.name) {
                let target = root.appendingPathComponent(entry.name)
                if entry.existed {
                    let old = stage.appendingPathComponent("old-" + entry.name)
                    guard try old.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true
                    else { throw CocoaError(.fileReadCorruptFile) }
                    // Keep the old link intact until every file is back. On retry the
                    // target can already be the same inode, so use a fresh scratch name.
                    let scratch = stage.appendingPathComponent(UUID().uuidString)
                    try retain(old,as:scratch)
                    try replace(scratch,target)
                } else if unlink(target.path) != 0 && errno != ENOENT { throw posixError() }
            }
            guard unlink(manifest.path) == 0 else { throw posixError() }
        }
        try fm.removeItem(at:stage)
    }

    private static func posixError() -> NSError {
        NSError(domain:NSPOSIXErrorDomain,code:Int(errno))
    }
    private static func replace(_ source: URL, _ target: URL) throws {
        guard rename(source.path,target.path) == 0 else { throw posixError() }
    }
    private static func retain(_ source: URL, as destination: URL) throws {
        let fm = FileManager.default
        do { try fm.linkItem(at:source,to:destination) }
        catch { try fm.copyItem(at:source,to:destination) }
    }

    static func publish(_ files: [(URL,Data)], inject: (Int) throws -> Void = { _ in }) throws {
        guard let first = files.first else { return }
        let fm = FileManager.default, root = first.0.deletingLastPathComponent()
        guard Set(files.map { $0.0.lastPathComponent }).count == files.count,
              files.allSatisfy({ names.contains($0.0.lastPathComponent) && $0.0.deletingLastPathComponent().path == root.path })
        else { throw CocoaError(.fileWriteInvalidFileName) }
        try recover(root)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let stage = root.appendingPathComponent(journal,isDirectory:true)
        try fm.createDirectory(at:stage,withIntermediateDirectories:false)
        let manifest = stage.appendingPathComponent(marker)
        do {
            var entries = [Entry]()
            for (file,bytes) in files {
                let name = file.lastPathComponent, existed = fm.fileExists(atPath:file.path)
                try bytes.write(to:stage.appendingPathComponent("new-" + name))
                if existed {
                    guard try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true
                    else { throw CocoaError(.fileWriteUnknown) }
                    try retain(file,as:stage.appendingPathComponent("old-" + name))
                }
                entries.append(Entry(name:name,existed:existed))
            }
            try JSONEncoder().encode(entries).write(to:manifest,options:.atomic)
            for (i,pair) in files.enumerated() {
                try inject(i)
                try replace(stage.appendingPathComponent("new-" + pair.0.lastPathComponent),pair.0)
            }
            guard unlink(manifest.path) == 0 else { throw posixError() }
        } catch {
            try recover(root)
            throw error
        }
        try? fm.removeItem(at:stage)
    }
}
