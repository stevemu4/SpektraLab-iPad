#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation
import Observation

/// A Photos selection has a count before it has any readable URLs. Never lose that
/// denominator on a cloud failure, cancellation, or error midway through an album.
@MainActor @Observable
final class PadDirectImport {
    var stopping = false {
        didSet { if stopping { cancelPreparation?() } }
    }
    @ObservationIgnored var cancelPreparation: (() -> Void)?
    private var stopped: Bool {
        if Task.isCancelled { stopping = true }
        return stopping
    }
    var picked = 0
    var prepared = 0
    var added = 0
    var existing = 0
    var failed = 0
    var firstError: String?
    var album: String?
    var staging: URL?
    var sourceID: MacSource.ID?
    var remaining: Int { max(0,picked - added - existing - failed) }
    var summary: String {
        var line = stopping ? "已停止导入。" : ""
        line += "已导入 \(added) 张，已有 \(existing) 张，失败 \(failed) 张，未处理 \(remaining) 张。"
        if let firstError { line += "\n" + firstError }
        return line
    }
    func clean() {
        if let staging { PadPhotosImport.discardGroup(staging) }
        staging = nil
    }
    nonisolated static let reserve: Int64 = 1_000_000_000
    nonisolated static let chunk = 20
    nonisolated static func check(_ folder: URL, bytes: Int64, capacity: Int64? = nil) throws {
        let values = try folder.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey,.volumeAvailableCapacityKey])
        guard let available = capacity ?? values.volumeAvailableCapacityForImportantUsage ?? values.volumeAvailableCapacity.map(Int64.init) else {
            throw Issue(text:"无法核对剩余空间，请稍后重试。")
        }
        let missing = max(0,bytes - min(max(available,0),Int64.max - reserve) + reserve)
        if missing > 0 { throw Issue(text:"空间不足，需再释放 \(ByteCountFormatter.string(fromByteCount:missing,countStyle:.file))，包含为设备预留的 1 GB。") }
    }
    struct Issue: LocalizedError {
        var text: String
        var errorDescription: String? { text }
    }
    // The provider may not expose sizes until it supplies the file. Check the
    // reserve before each request and the known size again before writing bytes.
    func prepare(count: Int, in folder: URL, copy: (Int) async throws -> URL?,
                 progress: (Int,Int) -> Void) async throws -> [URL] {
        picked = count
        staging = folder
        var files: [URL] = []
        progress(0,count)
        for index in 0..<count {
            guard !stopped else { break }
            try Self.check(folder,bytes:0)
            let file = try await copy(index)
            guard !stopped else { break }
            if let file {
                files.append(file)
                prepared += 1
            } else {
                failed += 1
                if firstError == nil { firstError = "部分原片无法读取。请检查设备空间，或在「照片」中下载原片。" }
            }
            progress(index+1,count)
        }
        return files
    }

    nonisolated static func batchSizes(_ sizes: [Int64]) -> [Int64] {
        stride(from:0,to:sizes.count,by:chunk).map { start in
            sizes[start..<min(start+chunk,sizes.count)].reduce(Int64(0)) { sum, size in
                sum + min(size,Int64.max - reserve - sum)
            }
        }
    }

    func run(_ urls:[URL],into target:MacSource,store:any MacLibraryData,
             progress:(String)->Void) async throws {
        sourceID = target.id
        guard !stopped else { return }
        let token = PadActivity.shared.begin()
        defer { PadActivity.shared.end(token) }
        let seen = try await store.existingFiles(in:target.id)
        guard !stopped else { return }
        let root = target.url ?? ImportService.root
        let plan = Task.detached(priority:.userInitiated) {
            var pending = [URL](), duplicates = [URL](), sizes = [Int64]()
            for url in urls {
                try Task.checkCancellation()
                guard let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize else { throw CocoaError(.fileReadUnknown) }
                if seen.holds(path:url.path,name:url.lastPathComponent,size:size) {
                    duplicates.append(url)
                } else {
                    pending.append(url)
                    sizes.append(Int64(size))
                }
            }
            return (pending, duplicates, Self.batchSizes(sizes))
        }
        cancelPreparation = { plan.cancel() }
        defer { cancelPreparation = nil }
        let (pending,duplicates,sizes): ([URL],[URL],[Int64])
        do { (pending,duplicates,sizes) = try await plan.value }
        catch is CancellationError { stopping = true; return }
        cancelPreparation = nil
        guard !stopped else { return }
        existing += duplicates.count
        PadPhotosImport.discard(duplicates)
        // Each committed chunk gives its staging space back. Include only files
        // still to import, in exactly the order used below (including the tail).
        guard let largest = sizes.max() else { return }
        try Self.check(root,bytes:largest)
        for (index,bytes) in sizes.enumerated() {
            guard !stopped else { break }
            let start = index * Self.chunk
            let batch = Array(pending[start..<min(start+Self.chunk,pending.count)])
            progress(L("Importing \((added+existing+failed).formatted()) / \(picked.formatted())"))
            let files = await Task.detached(priority:.userInitiated) {
                batch.map { MacImportFile(url:$0,header:MacHeaders.readIfReadable($0)) }
            }.value
            guard !stopped else { break }
            try Self.check(root,bytes:bytes)
            // Never interrupt the catalog transaction. Commit its counts before noticing Stop.
            let result = try await store.importChunk(files,into:target.id,copyIntoLibrary:true,album:album)
            added += result.added
            existing += result.existing
            failed += result.failed.count
            if firstError == nil { firstError = result.failed.values.first }
            album = album ?? result.album
            PadPhotosImport.discard(batch)
        }
    }
}
#endif
