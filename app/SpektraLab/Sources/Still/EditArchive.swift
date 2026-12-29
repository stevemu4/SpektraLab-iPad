import Foundation
import CryptoKit

/// One immutable folder per day. Mark the folder complete only after every file can be read back.
/// Never copy originals, working copies or previews into an edit backup.
enum EditArchive {
    static let names = ["layers.json","watermarks.json","doubles.json","variants.json","library.json"]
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
            guard allowed(name), try digest(url.appendingPathComponent(name)) == hash else { throw CocoaError(.fileReadCorruptFile) }
        }
        return receipt
    }
    @discardableResult static func keep(_ root: URL, beforeRestore: Bool = false, now: Date = Date(), preserving: URL? = nil) throws -> URL? {
        let fm = FileManager.default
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
            guard allowed(name), try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true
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
        for old in Array(daily.dropFirst(7)) + Array(safety.dropFirst(7)) where old != target {
            try? fm.removeItem(at:old)
        }
        return target
    }
    static func recoverAssets(_ backup: URL, to root: URL, receipt: Receipt) throws {
        for name in receipt.hashes.keys where !names.contains(name) {
            let target = root.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath:target.path) { continue }
            try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
            try FileManager.default.copyItem(at:backup.appendingPathComponent(name),to:target)
        }
    }
}

extension EditArchive {
    /// Stage the whole group on the same volume before the first replacement. Hard links retain the
    /// previous generation without duplicating a large catalog on a nearly full disk.
    static func publish(_ files: [(URL,Data)], inject: (Int) throws -> Void = { _ in }) throws {
        guard let first = files.first else { return }
        let root = first.0.deletingLastPathComponent()
        let fm = FileManager.default
        let staging = root.appendingPathComponent(".save-"+UUID().uuidString)
        try fm.createDirectory(at:staging,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:staging) }
        var previous = [URL?]()
        for (i,pair) in files.enumerated() {
            let (file,bytes) = pair
            try bytes.write(to:staging.appendingPathComponent("new\(i)"))
            if fm.fileExists(atPath:file.path) {
                guard try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true else { throw CocoaError(.fileWriteUnknown) }
                let old = staging.appendingPathComponent("old\(i)")
                do { try fm.linkItem(at:file,to:old) } catch { try fm.copyItem(at:file,to:old) }
                previous.append(old)
            } else { previous.append(nil) }
        }
        var count = 0
        do {
            for i in files.indices {
                try inject(i)
                guard rename(staging.appendingPathComponent("new\(i)").path,files[i].0.path) == 0 else {
                    throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno))
                }
                count += 1
            }
        } catch {
            for i in (0..<count).reversed() {
                if let old = previous[i] { _ = rename(old.path, files[i].0.path) }
                else { try? fm.removeItem(at:files[i].0) }
            }
            throw error
        }
    }
}
