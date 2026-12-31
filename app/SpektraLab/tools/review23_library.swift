import Foundation
#if os(iOS)
import UniformTypeIdentifiers
enum PadPhotoImportType {
    static func resolve(_ advertised: UTType, from url: URL) -> UTType { advertised }
}
enum PadDocumentPicker {
    static func pick(types:[UTType],multiple:Bool) async -> [URL]? { nil }
}
enum Log {
    enum Category { case library }
    static func warn(_ category:Category,_ message:String,_ data:[String:Int]) {}
}
#else
@MainActor final class PadActivity {
    static let shared = PadActivity()
    var owners = Set<UUID>()
    func begin() -> UUID { let id = UUID(); owners.insert(id); return id }
    func end(_ token: UUID) { precondition(owners.remove(token) != nil) }
}
#endif
func L(_ text:String) -> String { text }
enum ImportService { static var root:URL { FileManager.default.temporaryDirectory } }
struct MacSource { typealias ID = UUID; let id = UUID(); var url:URL? }
struct MacImportFile { let url:URL; let header:Int? }
enum MacHeaders { static func readIfReadable(_ url:URL) -> Int? { nil } }
struct Existing: Sendable {
    let names:Set<String>
    func holds(path:String,name:String,size:Int?) -> Bool { names.contains(name) }
}
struct Chunk {
    var added:Int, existing:Int, failed:[String:String], album:String?
}
@MainActor protocol MacLibraryData {
    func existingFiles(in id:UUID) async throws -> Existing
    func importChunk(_ files:[MacImportFile],into id:UUID,copyIntoLibrary:Bool,album:String?) async throws -> Chunk
}

#if os(macOS)
@MainActor final class Store: MacLibraryData {
    var counts = [Int]()
    var stop: (() -> Void)?
    var names = Set<String>()
    func existingFiles(in id:UUID) async throws -> Existing { Existing(names:names) }
    func importChunk(_ files:[MacImportFile],into id:UUID,copyIntoLibrary:Bool,album:String?) async throws -> Chunk {
        precondition(copyIntoLibrary && files.count <= 20 && files.allSatisfy { FileManager.default.fileExists(atPath:$0.url.path) })
        if !counts.isEmpty { precondition(album == "test") }
        counts.append(files.count)
        stop?()
        return Chunk(added:files.count-2,existing:1,failed:["bad":"unsupported"],album:"test")
    }
}

@main struct ReviewImport {
    @MainActor static func main() async throws {
        let fm = FileManager.default, root = reviewTestRoot
        precondition(root.lastPathComponent.hasPrefix("tmp."))
        let staging = root.appendingPathComponent("PhotosImport")
        let old = staging.appendingPathComponent(UUID().uuidString)
        let other = staging.appendingPathComponent("not-a-group")
        let outside = root.appendingPathComponent(UUID().uuidString)
        let link = staging.appendingPathComponent(UUID().uuidString)
        for dir in [old,other,outside] { try fm.createDirectory(at:dir,withIntermediateDirectories:true) }
        try fm.createSymbolicLink(at:link,withDestinationURL:outside)
        PadPhotosImport.cleanPreviousLaunch()
        let live = try PadPhotosImport.freshFolder()
        PadPhotosImport.cleanPreviousLaunch()
        PadPhotosImport.discardGroup(outside)
        precondition(!fm.fileExists(atPath:old.path) && [other,outside,live,link].allSatisfy { fm.fileExists(atPath:$0.path) })

        let sizes = PadDirectImport.batchSizes(Array(repeating:500_000_000,count:60))
        precondition(sizes == [10_000_000_000,10_000_000_000,10_000_000_000])
        try PadDirectImport.check(root,bytes:sizes.max()!,capacity:25_000_000_000)
        let uneven = PadDirectImport.batchSizes(Array(repeating:1,count:20) + [95])
        precondition(uneven == [20,95])
        try PadDirectImport.check(root,bytes:95,capacity:1_000_000_095)
        do {
            try PadDirectImport.check(root,bytes:95,capacity:1_000_000_094)
            fatalError("missing reserve")
        } catch is PadDirectImport.Issue {}
        precondition(PadDirectImport.batchSizes([]).isEmpty)
        let target = MacSource(url:root)
        for mode in ["prepare","during","normal","duplicate","headers","failure"] {
            let job = PadDirectImport(), store = Store()
            let folder = try PadPhotosImport.freshFolder()
            var requests = 0
            let files = try await job.prepare(count:60,in:folder) { i in
                requests += 1
                if mode == "prepare" && i == 7 { job.stopping = true; return nil }
                if mode == "failure" && i == 0 { return nil }
                let url = folder.appendingPathComponent("\(i).dng")
                try Data([UInt8(i)]).write(to:url)
                return url
            } progress: { _,_ in }
            if mode == "during" { store.stop = { job.stopping = true } }
            if mode == "duplicate" { store.names = Set(files.map(\.lastPathComponent)) }
            try await job.run(files,into:target,store:store) { _ in
                if mode == "headers" { job.stopping = true }
            }
            precondition(job.added + job.existing + job.failed + job.remaining == 60)
            switch mode {
            case "prepare": precondition(requests == 8 && job.prepared == 7 && job.remaining == 60 && store.counts.isEmpty)
            case "during": precondition(store.counts == [20] && job.added == 18 && job.existing == 1 && job.failed == 1 && job.remaining == 40)
            case "normal": precondition(store.counts == [20,20,20] && job.added == 54 && job.remaining == 0)
            case "duplicate": precondition(store.counts.isEmpty && job.existing == 60)
            case "headers": precondition(store.counts.isEmpty && job.remaining == 60)
            default: precondition(store.counts == [20,20,19] && job.failed == 4 && job.remaining == 0)
            }
            job.clean()
            precondition(!fm.fileExists(atPath:folder.path) && fm.fileExists(atPath:live.path) && PadActivity.shared.owners.isEmpty)
        }
        print("PASS staging isolation, 30 GB and uneven batches, reserve boundary, 60 picks × 6 stop/dedup/error paths, activity tokens")
    }
}
#endif
