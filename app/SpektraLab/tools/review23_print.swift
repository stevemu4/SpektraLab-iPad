import Foundation
import CoreGraphics
import ImageIO

struct StudioLook: Codable, Equatable { let value:Int; init(_ n:Int) { value = n } }
struct WatermarkMark: Codable { let id:UUID }
struct Watermark { let mark: UUID }
struct FrameEdit: Codable {
    var params: Int
    var appliesFilm = true
    var watermarks: [Watermark] { [] }
}
struct LibraryFrame {
    let id:UUID
    var edit:FrameEdit
    var original:Self { self }
    var isAvailable = true
    var isComposite = false
}
struct ExportRecipe {
    enum Choice { case jpeg, full, sRGB, files }
    var format, size, colour, destination:Choice
}
enum ImportService { static let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true) }
enum FoundMaskKeeping { static func assets(_ edit:FrameEdit)->[String] { [] } }
struct FoundMaskFiles {
    static let shared = Self()
    func url(_ asset:String,in:UUID) async -> URL? { nil }
    static func fileName(_ asset:String) -> String { asset }
    static func isAsset(_ asset:String) -> Bool { false }
}
@MainActor final class PadActivity {
    static let shared = PadActivity()
    var owners = 0
    func begin() -> UUID { owners += 1; return UUID() }
    func end(_ token:UUID) { owners -= 1 }
    func ready() async throws { try Task.checkCancellation() }
    func foreground(_ work:@escaping @MainActor () async throws -> Void) async throws { try await work() }
}
@MainActor final class Model {
    var exporter:Model { self }
    var watermarks:Model { self }
    var darkroom:Model { self }
    var library:Model { self }
    var commit = "test"
    var isExporting = false
    var frames = [UUID:LibraryFrame]()
    var rendered = [Int]()
    var afterRender:(()->Void)?
    func frame(_ id:UUID) -> LibraryFrame? { frames[id] }
    func exportsPreview(_ f:LibraryFrame) -> Bool { false }
    func openSession(_ id:UUID) -> LibraryFrame? { nil }
    func mark(_ id:UUID) -> WatermarkMark? { nil }
    func load() {}
    func fileURL(_ id:UUID) -> URL { fatalError() }
    func withRenderedPhoto(_ id:UUID, recipe:ExportRecipe, snapshot:FrameEdit?,
                           consume:@MainActor (URL) async throws -> Void) async throws {
        let n = snapshot!.params
        let target = ImportService.root.appendingPathComponent("source.jpg")
        let ctx = CGContext(data:nil,width:64+n,height:64,bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(red:CGFloat(n)/14,green:0,blue:0,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:128,height:64))
        let out = CGImageDestinationCreateWithURL(target as CFURL,"public.jpeg" as CFString,1,nil)!
        CGImageDestinationAddImage(out,ctx.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(out))
        rendered.append(n)
        try await consume(target)
        afterRender?()
    }
}
extension StudioArchive {
    @MainActor static func contact(_ urls:[URL], in directory:URL) throws {
        try Data(urls.map(\.lastPathComponent).joined(separator:",").utf8).write(to:directory.appendingPathComponent("Contact.jpg"))
    }
}
@MainActor final class PadStudioStore {
    let model = Model()
    let root = ImportService.root.appendingPathComponent("StillStudio")
    var file:URL { root.appendingPathComponent("works.json") }
    var record = StudioRecord()
    var book:StudioBook { record.books[record.active] }
    var editions:[StudioVersion] { record.versions.filter { $0.book.id == book.id } }
    var error:String?
    var notice:String?
    var processing:String?
    var freezing = false
    var confirmStop = false
    var readOnly = false
    var failSave = false
    var route = StudioRoute.story
    var selectedEdition:UUID?
    var pendingPrint:StudioPrint?
    var pendingCount = 0
    var pauseAfterSnapshot = false
    var printReady = false
    var discardOnStop = false
    var missingPrint: StudioMissingPrint?
    var printToDelete: UUID?
    var worker:Task<Void,Never>?
    var proof:StudioLook?
    var focusKey = ""
    var map = [String:UUID]()
    func newBook() {}
    func message(_ s:String) { notice = s }
    func resolve(_ key:String) async -> LibraryFrame? { map[key].flatMap { model.frame($0) } }
    @discardableResult func persist()->Bool {
        if CommandLine.arguments.dropFirst(2).first == "before-index" { kill(getpid(),SIGKILL) }
        if failSave { return false }
        do { try JSONEncoder().encode(record).write(to:file,options:.atomic); return true }
        catch { return false }
    }
}

@main struct ReviewPrint {
    @MainActor static func main() async throws {
        let lab = PadStudioStore()
        if let action = CommandLine.arguments.dropFirst(2).first { return try await runChild(lab,action) }
        lab.record.books[0].order = ["one"]
        lab.model.isExporting = true
        lab.freeze()
        guard lab.worker == nil, (lab.error ?? lab.notice ?? "").contains("导出") else {
            print("FAIL: ordinary export silently blocked printing")
            exit(1)
        }
        lab.model.isExporting = false
        lab.error = nil
        let fm = FileManager.default
        let ids = (1...12).map { _ in UUID() }
        var a = StudioBook()
        a.name = "A"
        for (i,id) in ids.enumerated() {
            let key = "photo\(i+1)"
            a.order.append(key)
            a.layouts[key] = .full
            lab.map[key] = id
            lab.model.frames[id] = LibraryFrame(id:id,edit:FrameEdit(params:i+1))
        }
        var b = StudioBook()
        b.name = "B"; b.order = ["photo1"]
        lab.record.books = [a,b]
        lab.freeze()
        lab.pausePrint() // Before Edits.json has been published.
        await lab.worker?.value
        let early = try require(lab.printJobs().first?.item)
        precondition(lab.model.rendered.isEmpty && lab.removePrint(early.edition.id,completed:false))
        // All 12 originals available. Interrupt twice across separate stores,
        // reusing only the immutable snapshot and the four/eight checkpoints.
        let full = PadStudioStore()
        full.record.books = [a]
        full.map = lab.map
        full.model.frames = lab.model.frames
        full.model.afterRender = { if full.model.rendered.count == 4 { full.pausePrint() } }
        full.freeze()
        await full.worker?.value
        full.model.afterRender = nil
        let first = try require(full.printJobs().first?.item)
        let restart = PadStudioStore()
        restart.model.frames = lab.model.frames
        restart.model.frames[ids[9]]?.edit.params = 88
        restart.model.afterRender = { if restart.model.rendered.count == 4 { restart.pausePrint() } }
        restart.freeze(resuming:first)
        await restart.worker?.value
        restart.model.afterRender = nil
        let last = try require(restart.printJobs().first?.item)
        restart.freeze(resuming:last)
        await restart.worker?.value
        let twelve = try require(restart.record.versions.first)
        precondition(twelve.files == (1...12).map { String(format:"%03d.jpg",$0) })
        precondition(full.model.rendered + restart.model.rendered == Array(1...12))
        let allFolder = restart.directory(twelve)
        try checkPages(allFolder,Array(1...12))
        for (i,file) in twelve.files.enumerated() {
            precondition(StudioPrint.dimensions(allFolder.appendingPathComponent(file)) == "\(65+i)×64")
        }
        try await checkUnregistered(twelve,in:allFolder)
        let extra = allFolder.appendingPathComponent("unrelated.dng")
        try Data([42]).write(to:extra)
        precondition(!restart.removePrint(twelve.id,completed:true) && fm.fileExists(atPath:extra.path))
        try fm.removeItem(at:extra)
        precondition(restart.removePrint(twelve.id,completed:true))
        lab.model.afterRender = { lab.stopAndDiscardPrint() }
        lab.freeze()
        await lab.worker?.value
        lab.model.afterRender = nil
        precondition(lab.printJobs().isEmpty && lab.record.versions.isEmpty)
        lab.model.rendered = []
        lab.model.afterRender = { if lab.model.rendered.count == 4 { lab.pausePrint() } }
        lab.freeze()
        await lab.worker?.value
        let paused = try require(lab.printJobs().first?.item)
        let dir = lab.directory(paused.edition)
        let edits = dir.appendingPathComponent("Edits.json")
        let bytes = try Data(contentsOf:edits)
        precondition(lab.model.rendered == [1,2,3,4] && PadActivity.shared.owners == 0)
        let completed = try Data(contentsOf:dir.appendingPathComponent("004.jpg"))
        let bad = UUID()
        let broken = lab.root.appendingPathComponent(bad.uuidString)
        try fm.createDirectory(at:broken,withIntermediateDirectories:false)
        try Data().write(to:broken.appendingPathComponent("Pending"))
        try Data("{".utf8).write(to:broken.appendingPathComponent("Edits.json"))
        lab.record.active = 1
        lab.findUnfinishedPrint()
        precondition(lab.pendingPrint == nil && lab.printJobs().count == 2 && lab.error == nil)
        precondition(lab.printJobs().contains { $0.id == bad && $0.item == nil })
        // A syntactically valid job with a mismatched asset must not block
        // a new print of the very same book.
        let tampered = UUID()
        let tamperDir = lab.root.appendingPathComponent(tampered.uuidString)
        let marks = tamperDir.appendingPathComponent("Watermarks")
        try fm.createDirectory(at:marks,withIntermediateDirectories:true)
        try Data().write(to:tamperDir.appendingPathComponent("Pending"))
        var invalid = paused
        invalid.edition.id = tampered
        invalid.edition.book.id = b.id
        let png = UUID().uuidString + ".png"
        try Data([0]).write(to:marks.appendingPathComponent(png))
        invalid.assets["Watermarks/" + png] = "incorrect"
        try JSONEncoder().encode(invalid).write(to:tamperDir.appendingPathComponent("Edits.json"))
        precondition(lab.printJobs().contains { $0.id == tampered && $0.item == nil })
        lab.model.afterRender = nil
        lab.freeze()
        await lab.worker?.value
        precondition(lab.removePrint(tampered,completed:false))
        let other = try require(lab.record.versions.first)
        precondition(other.book.id == b.id && lab.printJobs().count == 2)
        precondition(lab.removePrint(bad,completed:false) && !fm.fileExists(atPath:broken.path))
        precondition(!lab.removePrint(other.id,completed:false))
        lab.error = nil
        let source = ImportService.root.appendingPathComponent("source.jpg")
        let alias = lab.root.appendingPathComponent(UUID().uuidString)
        try fm.createSymbolicLink(at:alias,withDestinationURL:dir)
        precondition(!lab.removePrint(UUID(uuidString:alias.lastPathComponent)!,completed:false))
        lab.error = nil
        try fm.removeItem(at:alias)
        // Simulate older media, edited after the snapshot, plus a deleted
        // original whose PDF page must be left out without shifting pixels.
        lab.model.frames[ids[0]] = nil  // its JPEG is already present
        lab.model.frames[ids[5]] = nil
        lab.model.frames[ids[7]]?.edit.params = 99
        lab.model.rendered = []
        lab.freeze(resuming:paused)
        await lab.worker?.value
        let missing = try require(lab.missingPrint)
        precondition(missing.indices == [5] && lab.record.versions.count == 1)
        precondition(lab.model.rendered == [5,7,8,9,10,11,12])
        precondition(fm.fileExists(atPath:dir.appendingPathComponent("Pending").path))
        // A stale album with the correct page count must not shortcut binding.
        let wrongFiles = (1...11).map { _ in dir.appendingPathComponent("001.jpg") }
        var wrongLayout = a
        wrongLayout.order.removeLast()
        try StudioArchive.album(wrongFiles,book:wrongLayout,in:dir)
        lab.missingPrint = nil
        lab.freeze(resuming:missing.item,omitting:missing.indices)
        await lab.worker?.value
        let result = try require(lab.record.versions.last)
        let expected = (1...12).filter { $0 != 6 }
        let files = expected.map { String(format:"%03d.jpg",$0) }
        precondition(result.files == files && result.book.order == expected.map { "photo\($0)" })
        precondition(result.looks.compactMap { $0?.value } == expected && result.sizes == expected.map { "\($0+64)×64" })
        precondition(lab.book.id == a.id && lab.book.order == a.order && lab.record.versions.count == 2)
        precondition(lab.model.rendered == [5,7,8,9,10,11,12] && PadActivity.shared.owners == 0)
        let original = try Data(contentsOf:edits)
        let checkpoint = try Data(contentsOf:dir.appendingPathComponent("004.jpg"))
        let contact = try String(contentsOf:dir.appendingPathComponent("Contact.jpg"),encoding:.utf8)
        precondition(bytes == original && completed == checkpoint && contact == files.joined(separator:","))
        try checkPages(dir,expected)
        let jpegNames = try fm.contentsOfDirectory(atPath:dir.path).filter { $0.hasSuffix(".jpg") && $0 != "Contact.jpg" }
        precondition(jpegNames.sorted() == files)
        let otherDir = lab.directory(other)
        try fm.removeItem(at:otherDir.appendingPathComponent("Edits.json")) // legacy version
        let badIndex = Data("{malformed".utf8)
        try badIndex.write(to:lab.file)
        let recovered = PadStudioStore()
        recovered.loadPrintIndex()
        precondition(!recovered.readOnly && Set(recovered.record.versions.map(\.id)) == [result.id,other.id])
        let copies = try fm.contentsOfDirectory(at:lab.root,includingPropertiesForKeys:nil).filter {
            $0.lastPathComponent.hasPrefix("works-corrupt-")
        }
        let copy = try Data(contentsOf:require(copies.first))
        precondition(copies.count == 1 && copy == badIndex)
        try fm.removeItem(at:lab.file)
        let restored = try lab.printArchive.load().record
        precondition(restored.versions.count == 2)
        // Ensure a traversal entry and a symlink can never become share URLs.
        let fake = UUID()
        let forged = lab.root.appendingPathComponent(fake.uuidString)
        try fm.createDirectory(at:forged,withIntermediateDirectories:false)
        var v = other
        v.id = fake; v.files = ["../../source.jpg"]
        let metadata = forged.appendingPathComponent("Edition.json")
        try JSONEncoder().encode(v).write(to:metadata)
        let rejected = try lab.printArchive.load().record
        precondition(rejected.versions.count == 2)
        v.files = ["001.jpg"]
        try JSONEncoder().encode(v).write(to:metadata)
        try fm.createSymbolicLink(at:forged.appendingPathComponent("001.jpg"),withDestinationURL:source)
        let refused = try lab.printArchive.load().record
        precondition(refused.versions.count == 2)
        let before = try Data(contentsOf:source)
        recovered.failSave = true
        precondition(!recovered.removePrint(result.id,completed:true) && recovered.record.versions.count == 2)
        precondition(fm.fileExists(atPath:dir.path))
        recovered.failSave = false
        precondition(recovered.removePrint(result.id,completed:true))
        let after = try Data(contentsOf:source)
        precondition(after == before && !fm.fileExists(atPath:dir.path))
        let remaining = try lab.printArchive.load().record
        precondition(remaining.versions.map(\.id) == [other.id] && fm.fileExists(atPath:otherDir.path))
        // Use the actual daily backup writer, including receipts and hashes.
        let library = ImportService.root.appendingPathComponent("library.json")
        func shelf(_ values:[UUID]) throws -> Data {
            try JSONSerialization.data(withJSONObject:["frames":values.map { ["id":$0.uuidString] }])
        }
        let older = try shelf([ids[0]])
        try older.write(to:library)
        func keep(_ record:StudioRecord,day:Int) throws -> URL {
            try JSONEncoder().encode(record).write(to:lab.file,options:.atomic)
            let date = Date(timeIntervalSince1970:Double(1_750_000_000 + day*86_400))
            return try require(EditArchive.keep(ImportService.root,now:date))
        }
        var backup = StudioRecord()
        backup.books[0].name = "oldest"
        _ = try keep(backup,day:0)
        backup.books[0].name = "trusted"
        backup.books[0].order = a.order
        backup.saved = [StudioPreset(name:"recipe",look:StudioLook(9))]
        backup.drafts[ids[0]] = StudioDraft(source:FrameEdit(params:1),trial:StudioLook(8))
        backup.writing = StudioWrite(bookID:backup.books[0].id,rows:[],value:StudioLook(1),batch:true)
        _ = try keep(backup,day:1)
        var wrong = backup
        wrong.books[0].name = "bad"
        wrong.active = 9
        _ = try keep(wrong,day:2)
        wrong.active = 0
        wrong.schema = 999
        _ = try keep(wrong,day:3)
        wrong.schema = 1
        let changed = try keep(wrong,day:4)
        wrong.books[0].name = "changed after backup"
        try JSONEncoder().encode(wrong).write(to:changed.appendingPathComponent("StillStudio/works.json"))
        try shelf([UUID()]).write(to:library)
        _ = try keep(wrong,day:5)
        try shelf(ids).write(to:library)

        var current = remaining
        current.books[0].name = "live"
        let healthy = try JSONEncoder().encode(current)
        try healthy.write(to:lab.file,options:.atomic)
        let untouched = try lab.printArchive.load().record
        let stillHealthy = try Data(contentsOf:lab.file)
        precondition(untouched.books[0].name == "live" && healthy == stillHealthy)
        for missing in [false,true] {
            if missing { try fm.removeItem(at:lab.file) }
            else { try badIndex.write(to:lab.file,options:.atomic) }
            let recovery = try lab.printArchive.load()
            guard recovery.record.books[0].name == "trusted" else {
                print("FAIL: missing or damaged index did not restore the newest compatible backup")
                exit(1)
            }
            precondition(recovery.record.versions.map(\.id) == [other.id])
            precondition(recovery.record.saved.first?.name == "recipe" && recovery.record.drafts[ids[0]]?.trial.value == 8)
            precondition(recovery.record.writing == nil && recovery.record.books[0].order == a.order)
            let durable = try JSONDecoder().decode(StudioRecord.self,from:Data(contentsOf:lab.file))
            precondition(durable.books[0].name == "trusted" && durable.versions.map(\.id) == [other.id])
        }
        let preserved = try fm.contentsOfDirectory(at:lab.root,includingPropertiesForKeys:nil).filter {
            $0.lastPathComponent.hasPrefix("works-corrupt-")
        }
        precondition(preserved.count == 2 && preserved.allSatisfy { (try? Data(contentsOf:$0)) == badIndex })
        // Missing the entire Studio directory, with no Edition.json at all.
        // Move only this test's disposable folder. The live catalog now
        // matches the verified shelf byte for byte.
        try older.write(to:library,options:.atomic)
        try fm.moveItem(at:lab.root,to:ImportService.root.appendingPathComponent("held-studio"))
        let onlyBackup = try lab.printArchive.load().record
        let liveBytes = try Data(contentsOf:library)
        precondition(onlyBackup.books[0].name == "trusted" && onlyBackup.versions.isEmpty)
        precondition(fm.fileExists(atPath:lab.file.path) && liveBytes == older)
        print("PASS: verified backup selection, scope, drafts, recipe, edition merge, original bytes and healthy-index preservation")
        let future = Data("{\"schema\":999}".utf8)
        try future.write(to:lab.file)
        let unknown = PadStudioStore()
        unknown.loadPrintIndex()
        let unchanged = try Data(contentsOf:lab.file)
        precondition(unknown.readOnly && future == unchanged)
        print("PASS: export conflict, pause, cross-book recovery, damaged job, 12 + 11 ordered JPEGs + PDF, immutable edits, index recovery, path safety, deletion")
    }

    @MainActor static func runChild(_ lab:PadStudioStore, _ action:String) async throws {
        lab.loadPrintIndex()
        if action == "before-index" {
            var book = StudioBook()
            for n in 1...3 {
                let key = "interrupted-\(n)", id = UUID()
                book.order.append(key); book.layouts[key] = .full
                lab.map[key] = id
                lab.model.frames[id] = LibraryFrame(id:id,edit:FrameEdit(params:n))
            }
            lab.record.books.append(book)
            lab.record.active = lab.record.books.count-1
            lab.freeze()
            await lab.worker?.value
        } else if action == "before-directory" {
            let item = try require(lab.printJobs().first?.item)
            _ = lab.removePrint(item.edition.id,completed:false)
        }
        exit(2) // Both children must reach the requested interruption.
    }

    static func interrupt(_ action:String) throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath:CommandLine.arguments[0])
        child.arguments = [ImportService.root.path,action]
        try child.run()
        child.waitUntilExit()
        precondition(child.terminationReason == .uncaughtSignal && child.terminationStatus == SIGKILL,action)
    }

    static func digests(_ dir:URL) throws -> [String:String] {
        let fm = FileManager.default
        var result = [String:String]()
        for name in try fm.subpathsOfDirectory(atPath:dir.path) {
            let url = dir.appendingPathComponent(name)
            if try fm.attributesOfItem(atPath:url.path)[.type] as? FileAttributeType == .typeRegular {
                result[name] = try EditArchive.digest(url)
            }
        }
        return result
    }

    @MainActor static func checkUnregistered(_ other:StudioVersion, in folder:URL) async throws {
        let fm = FileManager.default
        let baseline = try digests(folder)
        precondition(!baseline.isEmpty)
        func reopen() -> PadStudioStore {
            let lab = PadStudioStore()
            lab.loadPrintIndex()
            precondition(!lab.readOnly && lab.error == nil)
            return lab
        }
        for scenario in ["delete","interrupt","resume"] {
            let index = reopen().file
            let originalIndex = try EditArchive.digest(index)
            try interrupt("before-index")
            let lab = reopen()
            let item = try require(lab.printJobs().first?.item)
            let id = item.edition.id, dir = lab.directory(item.edition)
            let meta = dir.appendingPathComponent("Edition.json")
            let disk = try JSONDecoder().decode(StudioVersion.self,from:Data(contentsOf:meta))
            let files = try digests(dir)
            let unchanged = try EditArchive.digest(index)
            precondition(disk.id == id && disk.files == ["001.jpg","002.jpg","003.jpg"])
            precondition(files["Pending"] != nil && lab.printJobs().count == 1)
            precondition(unchanged == originalIndex && lab.record.versions.map(\.id) == [other.id])
            try checkPages(dir,[1,2,3])
            if scenario == "delete" {
                print("Verified SIGKILL after Edition.json: 3 JPEGs, PDF and Pending, works.json unchanged")
                let marker = folder.appendingPathComponent("Pending")
                try Data().write(to:marker)
                precondition(!lab.removePrint(other.id,completed:false))
                try fm.removeItem(at:marker)
                let pending = dir.appendingPathComponent("Pending")
                try fm.removeItem(at:pending)
                precondition(!lab.removePrint(id,completed:false) && fm.fileExists(atPath:meta.path))
                try Data().write(to:pending)
                let extra = dir.appendingPathComponent("unrelated.dng")
                try Data([42]).write(to:extra)
                precondition(!lab.removePrint(id,completed:false))
                let stillThere = try Data(contentsOf:extra)
                precondition(stillThere == Data([42]) && fm.fileExists(atPath:meta.path))
                try fm.removeItem(at:extra)
                let alias = dir.appendingPathComponent("099.jpg")
                try fm.createSymbolicLink(at:alias,withDestinationURL:folder.appendingPathComponent("001.jpg"))
                precondition(!lab.removePrint(id,completed:false) && fm.fileExists(atPath:meta.path))
                try fm.removeItem(at:alias)
                let bytes = try Data(contentsOf:meta)
                try fm.removeItem(at:meta)
                try fm.createSymbolicLink(at:meta,withDestinationURL:folder.appendingPathComponent("Edition.json"))
                precondition(!lab.removePrint(id,completed:false))
                try fm.removeItem(at:meta)
                try bytes.write(to:meta)
                let afterRefusals = try digests(dir)
                precondition(afterRefusals == files)
                print("PASS: blocked registered version, missing Pending, unexpected file and JPEG/Edition symlinks before deletion")
                lab.error = nil
                guard lab.removePrint(id,completed:false) else {
                    print("FAIL: deletePending refused unregistered edition with Pending + Edition.json")
                    exit(1)
                }
            } else if scenario == "interrupt" {
                try interrupt("before-directory")
                let interrupted = try digests(dir)
                precondition(interrupted == files.filter { $0.key != "Edition.json" })
                let next = reopen()
                precondition(next.printJobs().map(\.id) == [id] && next.record.versions.map(\.id) == [other.id])
                precondition(next.removePrint(id,completed:false))
                print("PASS: SIGKILL after unlinking only Edition.json, reopened as pending, second deletion succeeded")
            } else {
                lab.freeze(resuming:item)
                await lab.worker?.value
                let next = reopen()
                let edition = try require(next.record.versions.first { $0.id == id })
                precondition(next.record.versions.count == 2 && next.printJobs().isEmpty)
                precondition(edition.files == disk.files && edition.book.order == disk.book.order && lab.model.rendered.isEmpty)
                let bound = try digests(dir)
                precondition(bound["Pending"] == nil && edition.files.allSatisfy { bound[$0] == files[$0] })
                try checkPages(dir,[1,2,3])
                print("PASS: resumed all 3 JPEGs byte-for-byte, PDF order checked, registered once")
                precondition(next.removePrint(id,completed:true))
            }
            let final = reopen()
            let compared = try digests(folder)
            precondition(!fm.fileExists(atPath:dir.path) && final.printJobs().isEmpty)
            precondition(final.record.versions.map(\.id) == [other.id] && compared == baseline)
            print("PASS: \(scenario), reopened, all \(baseline.count) files of the other edition unchanged")
        }
    }

    static func require<T>(_ object:T?,line:UInt = #line) throws -> T {
        guard let object else { fatalError("Missing test result at \(line)") }
        return object
    }

    static func checkPages(_ folder:URL,_ expected:[Int]) throws {
        let pdf = try require(CGPDFDocument(folder.appendingPathComponent("Still.pdf") as CFURL))
        precondition(pdf.numberOfPages == expected.count)
        for (i,n) in expected.enumerated() {
            let page = try require(pdf.page(at:i+1))
            let ctx = CGContext(data:nil,width:90,height:60,bitsPerComponent:8,bytesPerRow:360,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.scaleBy(x:0.1,y:0.1)
            ctx.drawPDFPage(page)
            let red = ctx.data!.assumingMemoryBound(to:UInt8.self)[30*360+45*4]
            precondition(abs(Int(red) - (255*n/14)) < 8, "Unexpected photo on PDF page \(i+1)")
        }
    }
}
