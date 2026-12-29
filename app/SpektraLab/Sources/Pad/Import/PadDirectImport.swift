#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation
import Observation

/// A Photos selection has a count before it has any readable URLs. Never lose that
/// denominator on a cloud failure, cancellation, or error midway through an album.
@MainActor @Observable
final class PadDirectImport {
    var stopping = false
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
        if let staging { try? FileManager.default.removeItem(at:staging) }
        staging = nil
    }
    nonisolated static let reserve: Int64 = 1_000_000_000
    static let chunk = 20
    nonisolated static func check(_ folder: URL, bytes: Int64, capacity: Int64? = nil) throws {
        let values = try folder.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey,.volumeAvailableCapacityKey])
        guard let available = capacity ?? values.volumeAvailableCapacityForImportantUsage ?? values.volumeAvailableCapacity.map(Int64.init) else {
            throw Issue(text:"无法核对剩余空间，请稍后重试。")
        }
        let missing = max(0,bytes + reserve - available)
        if missing > 0 { throw Issue(text:"空间不足，需再释放 \(ByteCountFormatter.string(fromByteCount:missing,countStyle:.file))，包含为设备预留的 1 GB。") }
    }
    struct Issue: LocalizedError {
        var text: String
        var errorDescription: String? { text }
    }
    func run(_ urls:[URL],into target:MacSource,store:any MacLibraryData,
             progress:(String)->Void) async throws {
        sourceID = target.id
        guard !stopping else { return }
        let seen = try await store.existingFiles(in:target.id)
        let root = target.url ?? ImportService.root
        let pending = try await Task.detached(priority:.userInitiated) {
            var files = [URL]()
            var bytes: Int64 = 0
            for url in urls {
                guard let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize else { throw CocoaError(.fileReadUnknown) }
                if seen.holds(path:url.path,name:url.lastPathComponent,size:size) { continue }
                files.append(url)
                bytes += Int64(size)
            }
            if !files.isEmpty { try Self.check(root,bytes:bytes) }
            return files
        }.value
        existing += urls.count-pending.count
        for start in stride(from:0,to:pending.count,by:Self.chunk) {
            guard !stopping else { break }
            let batch = Array(pending[start..<min(start+Self.chunk,pending.count)])
            progress(L("Importing \((added+existing+failed).formatted()) / \(picked.formatted())"))
            let files = await Task.detached(priority:.userInitiated) {
                batch.map { MacImportFile(url:$0,header:MacHeaders.readIfReadable($0)) }
            }.value
            guard !stopping else { break }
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
