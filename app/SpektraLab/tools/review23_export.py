#!/usr/bin/env python3
"""Exercise the actual iPad journal and queue on macOS, with a deterministic
renderer, Photos receipt writer and foreground gate. Never opens a real library.
Run from app/SpektraLab: python3 tools/review23_export.py
"""
from pathlib import Path
import tempfile, subprocess, sys
app = Path(__file__).resolve().parents[1]
src = (app / 'Sources/Pad/Services/PadExportQueue.swift').read_text()
queue = src[src.index("struct PadExportJournal:"):src.index("struct PadExportRecovery:")]
stubs = r'''
import Foundation
import CryptoKit
import Observation
enum ImportService { static let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true) }
enum EditArchive {
    static func digest(_ url:URL) throws -> String {
        SHA256.hash(data:try Data(contentsOf:url)).map{ String(format:"%02x",$0) }.joined()
    }
}
enum MacExportFolder { static func isReachable(_ url: URL) -> Bool { FileManager.default.fileExists(atPath:url.path) } }
struct FrameEdit: Codable { var recipe:Int }
struct ExportRecipe: Codable {
    enum Dest: String, Codable { case share, files }
    var destination:Dest = .files
}
struct RenderProgress {
    enum Stage {case decode}
    var stage:Stage
    var fraction:Double
}
enum PHPhotoLibrary {enum Access {case readWrite,authorized,limited,denied}
    static func authorizationStatus(for:Access)->Access { .denied }
}
enum PHAsset { static func fetchAssets(withLocalIdentifiers:[String],options:Int?) -> [Int] { [] } }
@MainActor enum PadPhotoLibrary {
    static var exportsToPhotos = true
    static var photos = [String:Data]()
    enum Outcome { case saved, savedWithoutAlbum, denied, failed(String) }
    static func save(_ url:URL, named name:String, receipt:URL?) async -> Outcome {
        precondition(photos[name] == nil, "duplicate photo")
        let bytes = try! Data(contentsOf:url)
        photos[name] = bytes
        try! Data(name.utf8).write(to:receipt!)
        return .saved
    }
}
@MainActor final class PadActivity {
    static let shared = PadActivity()
    var active = 0
    func begin() -> Int { active += 1; return 1 }
    func end(_ owner:Int) { active -= 1 }
    func ready() async throws {try Task.checkCancellation()}
    func foreground(_ work:@escaping @MainActor () async throws -> Void) async throws {try await work()}
}
@MainActor final class ExportService {
    static var folder:URL { ImportService.root.appendingPathComponent("renders") }
    struct Item { let id:UUID; let fileName:String }
    struct Batch { let recipe:ExportRecipe; let items:[Item] }
    var edits = [UUID:FrameEdit]()
    var bad:UUID?
    var full:UUID?
    var calls = [UUID]()
    var hit:((UUID)->Void)?
    var isExporting = false
    func exportEdit(_ id:UUID) -> FrameEdit? { edits[id] }
    func withRenderedPhoto(_ id:UUID, recipe:ExportRecipe, snapshot:FrameEdit? = nil,
           progress:((RenderProgress)->Void)?=nil,consume:@MainActor (URL) async throws ->Void) async throws {
        calls.append(id)
        hit?(id)
        try Task.checkCancellation()
        if full == id { throw CocoaError(.fileWriteOutOfSpace) }
        guard bad != id, let current = edits[id] else { throw CocoaError(.fileReadNoSuchFile) }
        let url = ImportService.root.appendingPathComponent("render.tmp")
        try Data("\(id):\((snapshot ?? current).recipe)".utf8).write(to:url)
        try await consume(url)
    }
}
@MainActor final class AppServices {
    let exporter:ExportService
    init(_ service:ExportService) { exporter=service }
    var library:AppServices { self }
    func frame(_ id:UUID)->FrameEdit? { exporter.edits[id] }
}
@MainActor final class MacExportRun {
    static let shared=MacExportRun()
    var isRunning=false
    struct Line { enum State {case running(RenderProgress),saved(URL),failed(String)} }
    func start(_ ids:[UUID],recipe:ExportRecipe,folder:URL?,exporter:ExportService)->Bool {
        let batch=ExportService.Batch(recipe:recipe,items:ids.map{ .init(id:$0,fileName:"resume") })
        return PadExportQueue.shared.prepare(batch,folder:folder,exporter:exporter)
    }
}
'''
checks = r'''
@main struct Regression {
    @MainActor static func main() async throws {
        let fm=FileManager.default, root=ImportService.root, folder=root.appendingPathComponent("dest")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let service=ExportService(), model=AppServices(service)
        let ids=(1...50).map{ _ in UUID() }
        for id in ids { service.edits[id]=FrameEdit(recipe:22) }
        let batch=ExportService.Batch(recipe:ExportRecipe(), items:ids.enumerated().map {
            .init(id:$0.element,fileName:"test-\($0.offset).jpg")
        })
        let queue=PadExportQueue.shared
        func start() { precondition(queue.prepare(batch,folder:folder,exporter:service)) }
        func run() async {
            await queue.run(exporter:service,update:{ _,_ in },photos:{ _,_ in })
            precondition(PadActivity.shared.active == 0)
        }
        func resume() { queue.onLaunch(); queue.resume(model,folder:folder) }
        func count() throws ->Int {try fm.contentsOfDirectory(atPath:folder.path).filter{$0.hasSuffix(".jpg")}.count}
        func verify(_ skip:Set<Int> = [], recipe:Int=22) throws {
            let count=try count()
            guard count == 50-skip.count else { print("FAIL: expected \(50-skip.count) files, got \(count)");exit(1) }
            for (i,id) in ids.enumerated() where !skip.contains(i) {
                let name=batch.items[i].fileName
                let bytes=try Data(contentsOf:folder.appendingPathComponent(name))
                precondition(bytes==Data("\(id):\(recipe)".utf8) && PadPhotoLibrary.photos[name]==bytes)
            }
        }
        func reset() throws {
            queue.discard()
            try fm.removeItem(at:folder)
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            PadPhotoLibrary.photos=[:];service.calls=[];service.bad=nil;service.full=nil
            for id in ids { service.edits[id]=FrameEdit(recipe:22) }
        }
        service.bad=ids[2];start();await run()
        try verify([2])
        let first = try PadExportJournal.read()
        precondition(first.remaining==1 && PadPhotoLibrary.photos.count==49)
        service.edits[ids[0]]=nil
        service.edits[ids[2]]=FrameEdit(recipe:30);service.bad=nil
        service.calls=[]; resume();await run()
        try verify()
        precondition(service.calls == [ids[2]] && queue.canBegin)
        print("PASS 49/50 + retry only row 3, original edit, no duplicate photos")
        try reset()
        service.full=ids[4];start();await run()
        let n=try count()
        precondition(n==4 && service.calls.count==5)
        service.full=nil;service.edits[ids[1]]=nil;service.edits[ids[4]]=nil
        service.edits[ids[10]]=FrameEdit(recipe:33)
        service.calls=[];resume();await run()
        try verify([4]);precondition(!service.calls.contains(ids[1]))
        print("PASS disk full stops batch, completed source absent, missing pending photo isolated")
        try reset()
        start()
        service.hit={ id in if id == ids[3] { withUnsafeCurrentTask { $0?.cancel() } } }
        let pause=Task { @MainActor in await run() }
        await pause.value
        let paused=try PadExportJournal.read()
        precondition(paused.remaining==47)
        service.hit=nil
        service.edits[ids[8]]=FrameEdit(recipe:44)
        resume();await run();try verify()
        print("PASS pause retained checkpoint + snapshot")
        try reset()
        start()
        service.hit={ id in if id==ids[30] { try! fm.removeItem(at:folder.appendingPathComponent("test-1.jpg")) } }
        await run();service.hit=nil
        let changed=try PadExportJournal.read()
        precondition(changed.remaining==1)
        try verify([1])
        print("PASS file removed during run cannot count as a success")
        resume();await run();try verify()
        try reset()
        let old = PadExportJournal(id:UUID(),recipe:batch.recipe,rows:batch.items.map{.init(id:$0.id,name:$0.fileName,photo:.pending)})
        try old.write()
        precondition(!queue.canBegin)
        resume();await run();try verify()
        print("PASS legacy Build 22 journal")
    }
}
'''
if 'func exportEdit' not in queue and 'exporter.exportEdit' not in queue:
    stubs=stubs.replace('prepare(batch,folder:folder,exporter:exporter)','prepare(batch,folder:folder)')
    checks=checks.replace('prepare(batch,folder:folder,exporter:service)','prepare(batch,folder:folder)')
with tempfile.TemporaryDirectory(prefix="still-export-") as tmp:
    path=Path(tmp)
    (path/"Test.swift").write_text(stubs+queue+checks)
    subprocess.run(["swiftc","-parse-as-library","-module-cache-path",str(app/'build/review23-cache'),str(path/"Test.swift"),"-o",str(path/"test")],check=True)
    sys.exit(subprocess.run([str(path/"test"),str(path)],cwd=tmp).returncode)
