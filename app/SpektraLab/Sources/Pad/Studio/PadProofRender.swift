#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import UIKit
import ImageIO

// A private serial stream reuses the RAW decode. It does not publish to the
// ordinary strip's cache or change the current frame to render a candidate.
@MainActor
final class StudioRenderer {
    private let cache = NSCache<NSString,UIImage>()
    private let source = StripSource()
    private var tail: Task<Void,Never>?
    init() { cache.totalCostLimit = 28 << 20; cache.countLimit = 40 }

    func render(_ initial: LibraryFrame, look: StudioLook, model: AppServices) async -> UIImage? {
        let prior = tail
        let (token, release) = AsyncStream<Void>.makeStream()
        tail = Task { await prior?.value; for await _ in token {} }
        defer { release.finish() }
        await prior?.value
        if Task.isCancelled || initial.isComposite { return nil }
        let engine = model.darkroom
        var f = initial
        if engine.needsBringing(f,edit:f.edit) {
            guard await engine.bring(f,asked:false) == .here, let local = model.library.frame(f.id) else { return nil }
            f = local
        }
        if await engine.holdToItsFile(f), let fresh = model.library.frame(f.id) { f = fresh }
        let edit = look.applied(to:model.openSession(f.id)?.edit ?? f.edit).held(to:f.originalSize)
        guard !engine.needsBringing(f,edit:edit) else { return nil }
        _ = await engine.resolveLens(f)
        guard !Task.isCancelled, let plan = engine.cardPlan(f,edit:edit) else { return nil }
        let key = (f.id.uuidString + plan.key) as NSString
        if let image = cache.object(forKey:key) { return image }
        for _ in 0..<2 {
            if Task.isCancelled { return nil }
            let decode = !source.holds(plan.strip)
            let job = RenderJob(frameID:f.id,kind:.stockPreview,tier:.live,canvas:plan.canvas,
                what:look.label,decodesOriginal:decode,bandable:false,
                original:decode ? engine.openSize(f,edit:edit) : nil,printLayers:plan.layers.count,
                opens:plan.opens,slot:"still.studio",rawDecode:decode && engine.decodesRAW(f,edit:edit))
            guard engine.prepareCard(job,frame:f,edit:edit,plan:plan,strip:source,decodes:decode) else { return nil }
            let scheduler = model.scheduler
            let id = scheduler.submit(job)
            let result = await withTaskCancellationHandler {
                await scheduler.outcome(of:id)
            } onCancel: { Task { @MainActor in scheduler.cancel(id) } }
            let cg = engine.takeCard(id)
            engine.forget(id)
            guard !Task.isCancelled else { return nil }
            if case .finished = result, let cg {
                let image = UIImage(cgImage:cg)
                cache.setObject(image,forKey:key,cost:cg.bytesPerRow*cg.height)
                return image
            }
            source.drop()
        }
        return nil
    }
    // The card is deliberately small. A second, cancellable pass refines a
    // selected print or a magnified comparison without touching the live edit.
    func detail(_ original:LibraryFrame, look:StudioLook, model:AppServices) async -> UIImage? {
        let prior = tail
        let (token, release) = AsyncStream<Void>.makeStream()
        tail = Task { await prior?.value; for await _ in token {} }
        defer { release.finish() }
        await prior?.value
        let engine = model.darkroom
        guard !Task.isCancelled, !original.isComposite, !model.exporter.isExporting,
              var f = model.library.frame(original.id), !engine.isAway(f), f.original.isAvailable else { return nil }
        f.edit = look.applied(to:model.openSession(f.id)?.edit ?? f.edit).held(to:f.originalSize)
        let recipe = ExportRecipe(format:.jpeg,size:.longEdge(1600),colour:.sRGB,destination:.files)
        let made = model.exporter.prepared(f,recipe)
        guard !made.fromPreview, let src = made.source else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Still-Proof-" + UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at:url) }
        let planes = SceneLayerWire.priced(f.edit.layers,source:f.originalSize)
        let job = RenderJob(frameID:f.id,kind:.export,tier:.full,canvas:made.plan.engineCanvas,what:look.label,
            decodesOriginal:true,bandable:!made.plan.engineCuts,original:made.plan.decoded,
            printLayers:engine.printLayers(f,edit:f.edit),opens:made.plan.opens,
            scenePlanes:planes.planes,scenePlaneBytes:planes.bytes)
        let order = ExportOrder(format:.jpeg,colour:.sRGB,quality:96,url:url,metadataFrom:nil,
            adjustments:f.edit.editPassActs ? f.edit.adjustments : nil,
            layers:f.edit.editPassActs ? model.exporter.finishedLayers(f) : nil,printCrop:made.plan.printCrop)
        guard engine.prepareExport(job,frame:f,source:src,isRAW:made.isRAW,plan:made.plan,order:order) else { return nil }
        let scheduler = model.scheduler
        let id = scheduler.submit(job)
        let outcome = await withTaskCancellationHandler {
            await scheduler.outcome(of:id)
        } onCancel: { Task { @MainActor in scheduler.cancel(id) } }
        let result = engine.takeExport(id)
        engine.forget(id)
        guard !Task.isCancelled, case .finished = outcome, case .written = result else { return nil }
        let cg = await Task.detached(priority:.userInitiated) { StudioArchive.thumbnail(url,edge:1600) }.value
        return cg.map { UIImage(cgImage:$0) }
    }
    func clear() { source.drop(); cache.removeAllObjects() }
}

struct StudioPicture: View {
    let lab: PadStudioStore
    let key: String
    var look: StudioLook?
    var original = false
    var fullFrame = false
    var detail = false
    var measured: ((CGImage) -> Void)? = nil
    var stats: ((Double,Color) -> Void)? = nil
    @State private var bitmap: UIImage?
    @State private var refined = false
    @State private var failed = false
    @State private var attempt = 0
    private struct Request: Equatable { var key:String; var look:StudioLook?; var original:Bool; var attempt:Int; var detail:Bool }
    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let look, !original {
                    if let bitmap {
                        Image(uiImage:bitmap).resizable().scaledToFit()
                            .accessibilityLabel(look.summary).accessibilityIdentifier(refined ? "still.studio.detail" : "still.studio.rendered")
                    } else if failed {
                        Button { attempt += 1 } label: {
                            Label("重试",systemImage:"arrow.clockwise").font(.caption).frame(minHeight:44)
                        }.accessibilityIdentifier("still.studio.retry")
                    } else { ProgressView().tint(Color.white) }
                } else if let f = lab.frame(key) {
                    FrameView(frame:f,pointSize:max(geo.size.width,geo.size.height),contentMode:.fit,showsOriginal:original)
                        .task(id:f.id) { if original { lab.model.wantStartingPicture(f,edit:f.edit) } }
                } else if let row = lab.shotByID[key]?.row {
                    MacBrowserThumbnail(image:row,picture:geo.size)
                } else { Label("缺片",systemImage:"exclamationmark.triangle").font(.caption) }
            }
            .frame(width:geo.size.width,height:geo.size.height)
            .clipped()
        }
        .task(id:Request(key:key,look:look,original:original,attempt:attempt,detail:detail)) {
            bitmap = nil; failed = false; refined = false
            guard let look, !original else {
                if let stats, let f = await lab.resolve(key),
                   let cg = await PictureLoading.picture(f.picture,maxPixel:192)?.cgImage, !Task.isCancelled {
                    let mean = Self.mean(cg); stats(mean.0,mean.1)
                }
                return
            }
            if fullFrame { try? await Task.sleep(for:.milliseconds(75)) }
            guard !Task.isCancelled else { return }
            guard let frame = await lab.resolve(key) else { if !Task.isCancelled { failed = true }; return }
            let result = await lab.renderer.render(frame,look:look,model:lab.model)
            guard !Task.isCancelled else { return }
            bitmap = result; failed = result == nil
            if let cg = result?.cgImage {
                if let stats { let mean = Self.mean(cg); stats(mean.0,mean.1) }
                measured?(cg)
                if detail {
                    try? await Task.sleep(for:.milliseconds(290))
                    if !Task.isCancelled, let photo = await lab.renderer.detail(frame,look:look,model:lab.model), !Task.isCancelled {
                        bitmap = photo; refined = true
                    }
                }
            }
        }
    }
    static func mean(_ cg: CGImage) -> (Double,Color) {
        var bytes = [UInt8](repeating:0,count:4)
        bytes.withUnsafeMutableBytes { ptr in
            let c = CGContext(data:ptr.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.interpolationQuality = .high
            c?.draw(cg,in:CGRect(x:0,y:0,width:1,height:1))
        }
        let r = Double(bytes[0])/255, g = Double(bytes[1])/255, b = Double(bytes[2])/255
        return (0.2126*r+0.7152*g+0.0722*b,Color(red:r,green:g,blue:b))
    }
}

struct StudioFileImage: View {
    let url: URL
    var edge = 800
    @State private var image: UIImage?
    @State private var missing = false
    var body: some View {
        ZStack {
            if let image { Image(uiImage:image).resizable().scaledToFit() }
            else if missing { Label("缺少文件", systemImage:"exclamationmark.triangle") }
            else { ProgressView() }
        }
        .task(id:url) {
            image = nil; missing = false
            let file = url, length = edge
            let value = await Task.detached(priority:.userInitiated) { StudioArchive.thumbnail(file,edge:length) }.value
            guard !Task.isCancelled else { return }
            image = value.map { UIImage(cgImage:$0) }; missing = value == nil
        }
    }
}

enum StudioArchive {
    nonisolated static func thumbnail(_ url: URL, edge: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:edge,
            kCGImageSourceCreateThumbnailWithTransform:true
        ] as CFDictionary)
    }
    nonisolated static func album(_ files:[URL], book:StudioBook, in folder:URL) throws {
        let pages = StudioSpread.pages(book)
        let url = folder.appendingPathComponent("Still.pdf")
        var bounds = CGRect(x:0,y:0,width:900,height:600)
        guard let ctx = CGContext(url as CFURL,mediaBox:&bounds,nil) else {
            throw StudioIssue.reason("无法保存画册，请检查存储空间。")
        }
        let locations = Dictionary(uniqueKeysWithValues:zip(book.order,files))
        for page in pages {
            try Task.checkCancellation()
            ctx.beginPDFPage(nil)
            ctx.setFillColor(gray:0.965,alpha:1); ctx.fill(bounds)
            let boxes = page.boxes(in:bounds.size)
            for (key,box) in zip(page.keys,boxes) {
                try autoreleasepool {
                    guard let photo = locations[key], let cg = thumbnail(photo,edge:2200) else {
                        throw StudioIssue.reason("无法载入画册照片。")
                    }
                    let w = CGFloat(cg.width), h = CGFloat(cg.height)
                    let ratio = min(box.width/w,box.height/h)
                    let rect = CGRect(x:box.midX-w*ratio/2,y:bounds.height-box.midY-h*ratio/2,width:w*ratio,height:h*ratio)
                    ctx.draw(cg,in:rect)
                }
            }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        guard let check = CGPDFDocument(url as CFURL), check.numberOfPages == pages.count else {
            throw StudioIssue.reason("画册未能完整保存，请检查存储空间。")
        }
    }
    // A contact sheet accompanies the numbered, independently usable prints.
    @MainActor static func contact(_ urls:[URL], in directory: URL) throws {
        let cols = min(4,urls.count), rows = (urls.count+cols-1)/cols
        let cell = min(CGFloat(640), 6400 / CGFloat(max(rows,1)))
        let size = CGSize(width:CGFloat(cols)*cell+64, height:CGFloat(rows)*cell*0.78+92)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        let renderer = UIGraphicsImageRenderer(size:size,format:format)
        let data = renderer.jpegData(withCompressionQuality:0.93) { ctx in
            UIColor(white:0.89,alpha:1).setFill(); ctx.fill(CGRect(origin:.zero,size:size))
            ("Still   /   \(urls.count)" as NSString).draw(at:CGPoint(x:38,y:20),withAttributes:[.font:UIFont.systemFont(ofSize:30,weight:.semibold),.foregroundColor:UIColor.black])
            for (i,u) in urls.enumerated() {
                autoreleasepool {
                    guard let cg = thumbnail(u,edge:max(50,Int(cell))) else { return }
                    let img = UIImage(cgImage:cg)
                    let scale = min(cell*0.94/img.size.width,cell*0.66/img.size.height)
                    let mid = CGPoint(x:32+(CGFloat(i%cols)+0.5)*cell,y:69+(CGFloat(i/cols)*0.78+0.34)*cell)
                    let rect = CGRect(x:mid.x-img.size.width*scale/2,y:mid.y-img.size.height*scale/2,width:img.size.width*scale,height:img.size.height*scale)
                    img.draw(in:rect)
                    (String(format:"%02d",i+1) as NSString).draw(at:CGPoint(x:rect.minX,y:rect.maxY+2),withAttributes:[.font:UIFont.monospacedDigitSystemFont(ofSize:min(22,cell*0.06),weight:.medium),.foregroundColor:UIColor.darkGray])
                }
            }
        }
        try data.write(to:directory.appendingPathComponent("Contact.jpg"),options:.atomic)
    }
}

extension PadStudioStore {
    func directory(_ edition: StudioVersion) -> URL {
        root.appendingPathComponent(edition.id.uuidString,isDirectory:true)
    }
    func freeze() {
        guard !book.order.isEmpty, !readOnly, processing == nil, !model.exporter.isExporting else { return }
        let keys = book.order
        processing = "正在核对原片"
        worker = Task {
            var edition = StudioVersion(book:book,index:(editions.map(\.index).max() ?? 0)+1,
                files:[],looks:[],build:Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "21")
            edition.engine = model.darkroom.commit
            edition.sizes = []
            let folder = directory(edition)
            var completed = false
            defer {
                processing = nil
                if !completed { try? FileManager.default.removeItem(at:folder) }
            }
            do {
                var ids = [UUID]()
                for key in keys {
                    try Task.checkCancellation()
                    guard let f = await resolve(key), f.original.isAvailable, !f.isComposite,
                          !model.exporter.exportsPreview(f) else {
                        throw StudioIssue.unavailable(record.names[key] ?? "照片")
                    }
                    ids.append(f.id)
                    edition.looks.append(look(key))
                }
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let recipe = ExportRecipe(format:.jpeg,size:.full,colour:.sRGB,destination:.files)
                for (i,id) in ids.enumerated() {
                    try Task.checkCancellation()
                    processing = "定影  \(i+1) / \(keys.count)"
                    let name = String(format:"%03d.jpg",i+1)
                    let dest = folder.appendingPathComponent(name)
                    try await model.exporter.withRenderedPhoto(id,recipe:recipe) { url in
                        try FileManager.default.copyItem(at:url,to:dest)
                    }
                    guard StudioArchive.thumbnail(dest,edge:64) != nil else { throw StudioIssue.reason("第 \(i+1) 张无法读取，未保存此版。") }
                    if let s = CGImageSourceCreateWithURL(dest as CFURL,nil),
                       let info = CGImageSourceCopyPropertiesAtIndex(s,0,nil) as? [CFString:Any],
                       let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int {
                        edition.sizes?.append("\(w)×\(h)")
                    }
                    edition.files.append(name)
                }
                try Task.checkCancellation()
                let files = edition.files.map { folder.appendingPathComponent($0) }
                try StudioArchive.contact(files,in:folder)
                processing = "正在装订画册"
                let layout = edition.book
                let pdf = Task.detached(priority:.userInitiated) { try StudioArchive.album(files,book:layout,in:folder) }
                try await withTaskCancellationHandler { try await pdf.value } onCancel: { pdf.cancel() }
                try Task.checkCancellation()
                try JSONEncoder().encode(edition).write(to:folder.appendingPathComponent("Edition.json"),options:.atomic)
                record.versions.append(edition)
                guard persist() else { record.versions.removeLast(); return }
                completed = true; selectedEdition = edition.id; route = .fixed
            } catch is CancellationError { message("已取消定影，原有版本不变") }
            catch { self.error = "未生成新版本。\n" + error.localizedDescription }
        }
    }
}
#endif
