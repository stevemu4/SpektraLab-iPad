import Foundation
@main struct EditArchiveFaults {
 static func main() throws {
    let fm = FileManager.default
    let r = fm.temporaryDirectory.appendingPathComponent("still-edit-archive-"+UUID().uuidString)
    defer { try? fm.removeItem(at:r) }
    func rows(_ x: Int) -> [(URL,Data)] { EditArchive.names.map{ (r.appendingPathComponent($0),Data("{\"v\":\(x)}".utf8)) } }
    try EditArchive.publish(rows(1))
    for n in 0..<5 {
        var failed = false
        do { try EditArchive.publish(rows(2)) { if $0 == n { throw CocoaError(.fileWriteOutOfSpace) } } } catch { failed = true }
        precondition(failed)
        for (u,data) in rows(1) { let read = try Data(contentsOf:u); precondition(read == data) }
    }
    for i in 0..<8 {
        let now = Date(timeIntervalSince1970:Double(1690000000 + 86400*i))
        let a = try EditArchive.keep(r,now:now)
        try EditArchive.publish(rows(i+2))
        let b = try EditArchive.keep(r,now:now)
        precondition(a?.path == b?.path)
    }
    precondition(EditArchive.items(r).count == 7)
    let mask = r.appendingPathComponent("Masks/" + UUID().uuidString + "/fixture.spkmask")
    try fm.createDirectory(at:mask.deletingLastPathComponent(),withIntermediateDirectories:true)
    try Data("mask".utf8).write(to:mask)
    let safety = try EditArchive.keep(r,beforeRestore:true)!
    let receipt = try EditArchive.validate(safety)
    precondition(receipt.hashes.count == 6 && EditArchive.items(r).count == 8)
    try fm.removeItem(at:mask)
    try EditArchive.recoverAssets(safety,to:r,receipt:receipt)
    let restored = try Data(contentsOf:mask)
    precondition(restored == Data("mask".utf8))
    for day in 1...8 {
        _ = try EditArchive.keep(r,beforeRestore:true,now:Date().addingTimeInterval(Double(day*86400)),preserving:safety)
    }
    precondition(EditArchive.verifiedItems(r).count == 14 && fm.fileExists(atPath:safety.path))
    try Data("bad".utf8).write(to:safety.appendingPathComponent("layers.json"))
    do { _ = try EditArchive.validate(safety); fatalError() } catch {}
    precondition(EditArchive.verifiedItems(r).count == 13)
    print("PASS 5 rollback positions, 8 days / 7 copies, same-day dedup, mask recovery, safety backup, corrupt copy rejected")
 }
}
