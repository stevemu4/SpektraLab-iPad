import Foundation
@main struct EditArchiveFaults {
 static func main() throws {
    let fm = FileManager.default
    if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--interrupt" {
        let root = URL(fileURLWithPath:CommandLine.arguments[2], isDirectory:true)
        guard root.lastPathComponent.hasPrefix("still-edit-archive-"), let stop = Int(CommandLine.arguments[3]) else { exit(3) }
        let rows = EditArchive.names.map { (root.appendingPathComponent($0), Data(#"{"v":2}"#.utf8)) }
        try EditArchive.publish(rows) { if $0 == stop { kill(getpid(), SIGKILL) } }
        exit(4)
    }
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
    for n in 0..<5 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath:CommandLine.arguments[0])
        process.arguments = ["--interrupt",r.path,String(n)]
        try process.run()
        process.waitUntilExit()
        precondition(process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGKILL)
        // The next daily save must never snapshot a mixture of generations.
        let copy = try EditArchive.keep(r,beforeRestore:true)!
        for (u,data) in rows(1) {
            let live = try Data(contentsOf:u)
            let saved = try Data(contentsOf:copy.appendingPathComponent(u.lastPathComponent))
            guard live == data && saved == data else { print("FAIL mixed generation, stop",n,u.lastPathComponent); exit(1) }
        }
        try fm.removeItem(at:copy)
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
    // A legacy backup has no index. Neither it nor a new edit restore may
    // replace, recreate, or erase the independently owned Studio state.
    precondition(EditArchive.verifiedWorks(r).isEmpty)
    let works = r.appendingPathComponent("StillStudio/works.json")
    try fm.createDirectory(at:works.deletingLastPathComponent(),withIntermediateDirectories:true)
    let index = Data(#"{"schema":1,"active":0}"#.utf8)
    try index.write(to:works)
    let id = UUID(), second = UUID()
    func frameData(_ ids:[UUID]) throws -> Data {
        try JSONSerialization.data(withJSONObject:["frames":ids.map { ["id":$0.uuidString] }])
    }
    try EditArchive.publish([("library.json",[id]),("variants.json",[id,second]),("doubles.json",[])].map {
        (r.appendingPathComponent($0.0),try frameData($0.1))
    })
    let now = Date(timeIntervalSince1970:1900000000)
    let daily = try EditArchive.keep(r,now:now)!
    let copy = daily.appendingPathComponent("StillStudio/works.json")
    let detail = EditArchive.summaries(r).first { $0.url.lastPathComponent == daily.lastPathComponent }
    precondition(detail?.count == 2 && detail?.date == now)
    precondition(EditArchive.verifiedWorks(r).map { $0.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent } == [daily.lastPathComponent])
    let valid = try EditArchive.validate(daily)
    for newer in [Data(#"{"active":2}"#.utf8),Data("broken".utf8)] {
        try newer.write(to:works)
        try EditArchive.recoverAssets(daily,to:r,receipt:valid)
        let actual = try Data(contentsOf:works)
        precondition(actual == newer)
    }
    let broken = try EditArchive.keep(r,beforeRestore:true)!
    _ = try EditArchive.validate(broken)
    precondition(EditArchive.verifiedWorks(r).map { $0.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent } == [daily.lastPathComponent])
    try fm.removeItem(at:works)
    try EditArchive.recoverAssets(daily,to:r,receipt:valid)
    precondition(!fm.fileExists(atPath:works.path))
    try Data("{}".utf8).write(to:copy)
    precondition(EditArchive.verifiedWorks(r).isEmpty)
    do { _ = try EditArchive.validate(daily); fatalError() } catch {}
    print("PASS 5 SIGKILL positions, Studio index isolation and integrity, backup time and frame count")
    print("PASS 5 rollback positions, 8 days / 7 copies, same-day dedup, mask recovery, safety backup, corrupt copy rejected")
 }
}
