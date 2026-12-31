#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct StudioCanvas: View {
    @Bindable var lab: PadStudioStore
    @Binding var enlarged: Bool
    @Binding var originalPinned: Bool
    @GestureState private var holding = false
    var showOriginal: Bool { originalPinned || holding }
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    @State private var previousPan = CGSize.zero
    @State private var startScale: CGFloat = 1
    @GestureState private var adjustment = CGSize.zero

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let portrait = (lab.scene?.originalSize.height ?? 0) > (lab.scene?.originalSize.width ?? 0)
            let both = lab.route == .grid && wide == portrait && !enlarged
            Group {
                if both && wide {
                    HStack(spacing:6) { single; grid }
                } else if both {
                    VStack(spacing:5) { single; grid }
                } else if lab.route == .grid && !enlarged { grid }
                else { single }
            }.frame(width:geo.size.width,height:geo.size.height)
        }.onChange(of:lab.current) { _,_ in originalPinned = false; reset() }.onChange(of:lab.route) { _,r in if r == .grid { originalPinned = false } }
    }

    var touchingPrint: Bool {
        !showOriginal && lab.draft != nil && zoom == 1 && (lab.dial == .light || lab.dial == .colour)
    }
    func slide(_ movement:CGSize, _ size:CGSize) -> StudioLook? {
        guard touchingPrint, var q = lab.draft else { return nil }
        let x = Double(movement.width / max(size.width,220))
        let y = -Double(movement.height / max(size.height,220))
        let gain = [0.5,1.0,2.0][lab.step]
        if lab.dial == .light {
            if q.prints {
                q.light = min(3,max(-3,q.light+3*y*gain))
                q.chemistry.contrast = min(2,max(0.5,q.chemistry.contrast+x*gain))
            } else { q.exposure = min(8,max(-8,q.exposure+3*y*gain)) }
        } else {
            q.yellow = min(1,max(-1,q.yellow-x*gain))
            q.magenta = min(1,max(-1,q.magenta+y*gain))
        }
        return q
    }
    var guide:String {
        if lab.dial == .colour { return "↔ 冷暖   ↕ 绿与品红" }
        return lab.draft?.prints == true ? "↔ 软硬   ↕ 明暗" : "↕ 曝光"
    }
    var single: some View {
        GeometryReader { geo in
            ZStack(alignment:.bottomTrailing) {
                let live = adjustment == .zero ? nil : slide(adjustment,geo.size)
                StudioPicture(lab:lab,key:lab.current,look:showOriginal ? nil : (live ?? lab.draft),
                              original:showOriginal,fullFrame:true,detail:lab.route == .one || zoom > 1 || enlarged,
                              dragging:live != nil)
                    .scaleEffect(zoom).offset(pan).frame(width:geo.size.width,height:geo.size.height)
                    .background(Color(white:0.105)).clipped().contentShape(Rectangle())
                    .gesture(MagnifyGesture().onChanged { v in zoom = min(5,max(1,startScale*v.magnification)) }
                        .onEnded { _ in startScale = zoom; if zoom == 1 { reset() } })
                    .simultaneousGesture(DragGesture(minimumDistance:12).updating($adjustment) { value,state,_ in
                        if touchingPrint { state = value.translation }
                    }.onChanged { value in
                        if zoom > 1 { pan = clamped(value.translation,geo.size) }
                    }.onEnded { value in
                        if zoom > 1 { previousPan = pan; return }
                        if let next = slide(value.translation,geo.size) { lab.choose(next); return }
                        let x = value.translation.width, y = value.translation.height
                        guard max(abs(x),abs(y)) > 80 else { return }
                        if abs(x) > abs(y) { advance(x < 0 ? 1 : -1) }
                        else { lab.mark(lab.current,y < 0 ? 1 : -1); advance(1) }
                    })
                    .onTapGesture(count:2) { if zoom > 1 { reset() } else { zoom = 2.5; startScale = zoom } }
                    .onTapGesture { enlarged.toggle() }
                if touchingPrint {
                    Text(adjustment == .zero ? guide : slide(adjustment,geo.size)?.summary ?? guide)
                        .studioLabel().padding(12)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                        .allowsHitTesting(false)
                }
                if !enlarged && originalPinned {
                    Button("返回试片") { originalPinned = false }.buttonStyle(StudioPill(selected:true)).padding(12)
                } else if !enlarged {
                    Text("按住看原片").studioLabel(showOriginal).frame(minHeight:46).padding(.trailing,12)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:0).updating($holding) { _,state,_ in state = true })
                        .accessibilityAddTraits(.isButton).accessibilityAction { originalPinned.toggle() }
                } else {
                    StudioButton("退出全屏","arrow.down.right.and.arrow.up.left") { enlarged = false; reset() }
                        .background(.black.opacity(0.65),in:Circle()).padding(12)
                }
            }
        }
    }
    func reset() { zoom = 1; startScale = 1; pan = .zero; previousPan = .zero }
    func clamped(_ delta:CGSize,_ size:CGSize) -> CGSize {
        let w = size.width*(zoom-1)/2, h = size.height*(zoom-1)/2
        return CGSize(width:min(w,max(-w,previousPan.width + delta.width)),height:min(h,max(-h,previousPan.height + delta.height)))
    }
    func advance(_ direction:Int) {
        let ids = lab.rows.map(\.id)
        guard let i = ids.firstIndex(of:lab.current),ids.indices.contains(i+direction) else { lab.message("已到这一卷的边界"); return }
        lab.open(ids[i+direction],grid:lab.route == .grid)
    }
    var grid: some View {
        let tiles = lab.choices
        let columns = min(3,tiles.count)
        let rows = max(1,(tiles.count+max(columns,1)-1)/max(1,columns))
        return GeometryReader { proxy in
            let w = (proxy.size.width - CGFloat(columns-1)*3)/CGFloat(max(columns,1))
            let h = (proxy.size.height - CGFloat(rows-1)*3)/CGFloat(rows)
            VStack(spacing:3) {
                ForEach(0..<rows,id:\.self) { r in
                    HStack(spacing:3) {
                        ForEach(0..<columns,id:\.self) { c in
                            let i = r*columns+c
                            if tiles.indices.contains(i) { tile(tiles[i],index:i).frame(width:max(1,w),height:max(1,h)) }
                        }
                    }
                }
            }
        }
    }
    func axis(_ i:Int) -> String? {
        guard let look = lab.draft,let pos = [3,5,1,7].firstIndex(of:i) else { return nil }
        switch lab.dial {
        case .stock:
            guard look.stock?.isMonochrome == lab.mono else { return nil }
            return lab.mono ? ["更细","更粗","更硬","更软"][pos] : ["更冷","更暖","更浓","更素"][pos]
        case .light: return look.prints ? ["更软","更硬","更亮","更暗"][pos] : nil
        default: return nil
        }
    }
    func tile(_ option:StudioChoice,index:Int) -> some View {
        let chosen = option.look != nil && option.look == lab.draft && index == 4
        return Button {
            if option.original { lab.route = .one; originalPinned = true; return }
            if chosen { lab.route = .one }
            else if let look = option.look { lab.choose(look) }
        } label: {
            ZStack {
                Color(white:0.115)
                if option.look != nil || option.original {
                    StudioPicture(lab:lab,key:lab.current,look:option.look,original:option.original)
                    if let direction = axis(index) {
                        Text(direction).studioLabel(true).padding(7).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
                    }
                    Text(option.label).studioLabel(chosen).padding(6).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                } else { Text(option.label).font(.footnote).foregroundStyle(.secondary) }
            }
            .clipped().overlay { if chosen { Rectangle().strokeBorder(.white.opacity(0.88),lineWidth:2) } }
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .disabled(option.look == nil && !option.original)
        .accessibilityLabel([option.label,axis(index) ?? "",chosen ? "已选":""].joined(separator:" "))
        .accessibilityIdentifier("still.studio.cell.\(index)")
    }
}

// Local measurements use the rendered proof in sRGB. We sample the same
// location on each print, never infer a person's skin tone from colour.
private struct StudioSample {
    static let side = 32
    let ratio: CGFloat
    var rgb: [UInt8]
    init?(_ image:CGImage) {
        let n = Self.side
        ratio = CGFloat(image.width)/CGFloat(max(1,image.height))
        var bytes = [UInt8](repeating:0,count:n*n*4)
        let ok = bytes.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data:p.baseAddress,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,
                                    space:CGColorSpace(name:CGColorSpace.sRGB)!,
                                    bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .high
            c.draw(image,in:CGRect(x:0,y:0,width:n,height:n))
            return true
        }
        guard ok else { return nil }
        rgb = bytes
    }
    func light(_ i:Int) -> Double {
        Double(rgb[i*4])*0.2126 + Double(rgb[i*4+1])*0.7152 + Double(rgb[i*4+2])*0.0722
    }
    func best(_ key:String)->CGPoint {
        let n = Self.side
        var best = -Double.infinity, spot = CGPoint(x:0.5,y:0.5)
        for y in 2..<(n-2) {
            for x in 2..<(n-2) {
                let i = y*n+x, l = light(i)
                let c = [rgb[i*4],rgb[i*4+1],rgb[i*4+2]]
                let chroma = Double((c.max() ?? 0)-(c.min() ?? 0))
                let value = key == "高光" ? l : key == "暗部" ? -l : chroma
                // Prefer useful nearby contrast to a clipped or black margin.
                let local = abs(light(i+1)-light(i-1)) + abs(light(i-n)-light(i+n))
                let score = value + min(22,local*0.18) - 0.6*hypot(Double(x-16),Double(y-16))
                if score > best {
                    best = score
                    spot = CGPoint(x:(Double(x)+0.5)/Double(n),y:(Double(y)+0.5)/Double(n))
                }
            }
        }
        return spot
    }
    func luminance(_ p: CGPoint)->Int {
        let n = Self.side
        let x = min(n-2,max(1,Int(p.x*CGFloat(n)))), y = min(n-2,max(1,Int(p.y*CGFloat(n))))
        var sum = 0.0
        for yy in (y-1)...(y+1) { for xx in (x-1)...(x+1) { sum += light(yy*n+xx) } }
        return Int((sum/9).rounded())
    }
    func fit(_ g:CGSize)->CGSize {
        CGSize(width:min(g.width,g.height*ratio),height:min(g.height,g.width/ratio))
    }
}

struct StudioCompare: View {
    @Bindable var lab: PadStudioStore
    var scenes: ()->Void
    var save: (StudioLook)->Void
    var apply: ([String])->Void
    enum Mode: String,CaseIterable { case pair = "并排", split = "分割", blink = "闪看", scenes = "三张" }
    @State private var mode = Mode.pair
    @State private var scale:CGFloat = 1
    @State private var savedScale:CGFloat = 1
    @State private var offset = CGSize.zero
    @State private var savedOffset = CGSize.zero
    @State private var split:CGFloat = 0.5
    @GestureState private var pressing = false
    @State private var samples: [Int:StudioSample] = [:]
    @State private var spot: CGPoint?
    @State private var category = ""
    @State private var pick = false
    var indices:[Int] { Array(lab.compareIndices.filter { lab.candidates.indices.contains($0) }.prefix(mode == .pair ? 4 : mode == .scenes ? 3 : 2)) }
    var body: some View {
        VStack(spacing:6) {
            HStack(spacing:8) {
                StudioButton("回试片","chevron.left") {lab.route = .one}.accessibilityIdentifier("still.studio.back")
                Picker("方式",selection:$mode) {
                    ForEach(Mode.allCases,id:\.self) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.segmented).frame(maxWidth:330)
                if mode == .scenes {
                    StudioButton("替换样片","photo.stack") { scenes() }.accessibilityIdentifier("still.studio.scenes")
                }
                Spacer()
                Button(scale == 1 ? "同步放大":"全图") { if scale > 1 { reset() } else { scale = 2.7; savedScale = scale } }
                    .buttonStyle(StudioPill()).accessibilityIdentifier("still.studio.zoom")
                if lab.candidates.count > 2 {
                    Menu {
                        ForEach(lab.candidates.indices,id:\.self) { i in
                            Button { swap(i) } label: { Label(letter(i)+"  "+lab.candidates[i].summary,systemImage:indices.contains(i) ? "checkmark":"plus") }
                        }
                    } label: { Text("换候选").frame(minHeight:44) }
                }
            }.padding(.horizontal,12)
            HStack(spacing:4) {
                ForEach(indices,id:\.self) { i in
                    let q = lab.candidates[i]
                    Menu {
                        Button("用在这张") { lab.choose(q); lab.route = .one; lab.apply(q,keys:[lab.current],batch:false) }
                        Button("套到圈中 \(lab.book.order.count) 张") { lab.proof = q; apply(lab.book.order) }.disabled(lab.book.order.isEmpty)
                        Button("存入配方本") { save(q) }
                        Button("继续细调") { lab.choose(q); lab.route = .grid }
                    } label: {
                        HStack(spacing:8) {
                            Text(letter(i)).font(.headline).foregroundStyle(.black).frame(width:30,height:30).background(Color(white:0.86),in:Circle())
                            VStack(alignment:.leading,spacing:2) {
                                Text(q.name).font(.subheadline.weight(.semibold))
                                Text(caption(q,i)).font(.caption).foregroundStyle(.secondary)
                            }.lineLimit(2).minimumScaleFactor(0.72)
                            Spacer(minLength:0);Image(systemName:"chevron.down").font(.caption)
                        }.padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:52).background(.white.opacity(0.065))
                    }.accessibilityIdentifier("still.studio.candidate.\(i)")
                }
            }
            GeometryReader { geo in
                if mode == .split || mode == .blink {
                    let width = geo.size.width
                    ZStack {
                        if let last = indices.last { picture(lab.current,last) }
                        if let first = indices.first {
                            picture(lab.current,first).mask(alignment:.leading) {
                                Rectangle().frame(width:width * (mode == .split ? split : (pressing ? 0:1)))
                            }
                        }
                        if mode == .split {
                            ZStack {
                                Rectangle().fill(.white).frame(width:1.5)
                                Image(systemName:"arrow.left.and.right").studioLabel(true)
                            }.frame(width:48).contentShape(Rectangle()).position(x:width*split,y:geo.size.height/2)
                                .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("still.wipe")).onChanged { v in
                                    split = min(0.98,max(0.02,v.location.x/max(width,1)))
                                })
                        }
                    }.coordinateSpace(name:"still.wipe")
                } else {
                    let list = mode == .scenes ? lab.sampleKeys : [lab.current]
                    VStack(spacing:3) {
                        ForEach(list,id:\.self) { key in
                            if mode == .pair && indices.count == 4 {
                                VStack(spacing:3) {
                                    HStack(spacing:3) { ForEach(Array(indices.prefix(2)),id:\.self) { i in picture(key,i) } }
                                    HStack(spacing:3) { ForEach(Array(indices.suffix(2)),id:\.self) { i in picture(key,i) } }
                                }
                            } else if mode == .pair && geo.size.height > geo.size.width {
                                VStack(spacing:3) { ForEach(indices,id:\.self) { i in picture(key,i) } }
                            } else {
                                HStack(spacing:3) { ForEach(indices,id:\.self) { i in picture(key,i) } }
                            }
                        }
                    }
                }
            }
            if mode == .pair {
                HStack(spacing:6) {
                    Text("看点").font(.footnote.weight(.medium)).padding(.trailing,4)
                    ForEach(["高光","暗部","色彩"],id:\.self) { name in
                        Button(name) {
                            if category == name { reset() }
                            else if let i = indices.first, let sample = samples[i] { focus(sample.best(name),name) }
                            else { lab.message("等第一张试片冲洗完成") }
                        }.buttonStyle(StudioPill(selected:category == name))
                            .accessibilityIdentifier("still.studio.focus."+name)
                    }
                    Button("选一点") { reset(); pick = true }.buttonStyle(StudioPill(selected:pick || category == "选点"))
                    Text(pick ? "轻点任一照片选看肤色或细节" : spot == nil ? "同步缩放 · 点上方配方名采用或存储" : "同一区域亮度 · 0–255")
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }.padding(.horizontal,10)
            } else if mode == .blink {
                Text(pressing ? "松开回到左侧配方":"按住闪看右侧配方").font(.headline).frame(minWidth:220,minHeight:48)
                    .background(.white.opacity(0.13),in:Capsule())
                    .gesture(DragGesture(minimumDistance:0).updating($pressing) { _,state,_ in state = true })
            } else {
                Text(mode == .scenes ? "取本组样片 · 点相片叠层可替换，双击照片同步放大" : "双击或捏合放大，拖动同步查看细节 · 点配方名采用或存储")
                    .font(.footnote).foregroundStyle(.secondary).frame(height:32)
            }
        }.padding(.vertical,4)
        .onChange(of:mode) { _,_ in reset() }
    }
    func swap(_ i:Int) {
        var order = lab.compareIndices
        if let n = order.firstIndex(of:i) { order.remove(at:n) }
        order.insert(i,at:0)
        lab.compareIndices = Array(order.prefix(4))
    }
    func letter(_ index:Int)->String { ["A","B","C","D"][index] }
    func reset() { scale = 1; savedScale = 1; offset = .zero; savedOffset = .zero; pick = false; category = ""; spot = nil }
    func caption(_ q:StudioLook,_ i:Int)->String {
        guard let spot, let sample = samples[i], let anchor = indices.first, let ref = samples[anchor] else {
            return q.paperName + "  " + q.summary.dropFirst(q.label.count)
        }
        let v = sample.luminance(spot)
        return q.paperName + (anchor == i ? "  ·  亮度 \(v)" : "  ·  \(v)  比 \(letter(anchor)) " + String(format:"%+d",v-ref.luminance(spot)))
    }
    func focus(_ point:CGPoint,_ name:String) {
        reset(); category = name; spot = point
        scale = 3.2; savedScale = scale
    }
    func placement(_ g:CGSize,_ i:Int)->CGSize {
        let fit = samples[i]?.fit(g) ?? g
        let dx = (0.5-(spot?.x ?? 0.5))*fit.width*scale
        let dy = (0.5-(spot?.y ?? 0.5))*fit.height*scale
        return CGSize(width:dx+offset.width*g.width,height:dy+offset.height*g.height)
    }
    func pinpoint(_ point:CGPoint,_ size:CGSize,_ i:Int) {
        guard pick, let sample = samples[i] else { return }
        let fit = sample.fit(size)
        let x = 0.5 + (point.x-size.width/2)/max(1,fit.width)
        let y = 0.5 + (point.y-size.height/2)/max(1,fit.height)
        if (0...1).contains(x) && (0...1).contains(y) { focus(CGPoint(x:x,y:y),"选点") }
        else { lab.message("请点在画面内") }
    }
    func picture(_ key:String,_ i:Int)->some View {
        GeometryReader { g in
            StudioPicture(lab:lab,key:key,look:lab.candidates[i],detail:scale > 1 && mode != .scenes,
                    measured:{ image in
                        if key == lab.current { samples[i] = StudioSample(image) }
                    })
                .scaleEffect(scale).offset(placement(g.size,i))
                .frame(width:g.size.width,height:g.size.height)
                .background(Color(white:0.098)).clipped().contentShape(Rectangle())
                .gesture(MagnifyGesture().onChanged { m in scale = max(1,min(6,savedScale*m.magnification)) }
                    .onEnded { _ in savedScale = scale; if scale <= 1 { reset() } })
                .simultaneousGesture(DragGesture().onChanged { v in
                    if spot != nil {
                        let shift = placement(g.size,i)
                        savedOffset = CGSize(width:shift.width/max(1,g.size.width),height:shift.height/max(1,g.size.height))
                        spot = nil; category = ""
                    }
                    let edge = (scale-1)/2
                    offset = CGSize(width:min(edge,max(-edge,savedOffset.width+v.translation.width/max(g.size.width,1))),
                                    height:min(edge,max(-edge,savedOffset.height+v.translation.height/max(g.size.height,1))))
                }.onEnded { _ in savedOffset = offset })
                .onTapGesture(count:2) { if scale > 1 { reset() } else { scale = 3; savedScale = scale } }
                .onTapGesture(coordinateSpace:.local) { location in pinpoint(location,g.size,i) }
                .overlay {
                    if spot != nil {
                        Circle().strokeBorder(.black.opacity(0.65),lineWidth:3)
                            .overlay { Circle().strokeBorder(.white.opacity(0.85),lineWidth:1) }
                            .frame(width:24,height:24).allowsHitTesting(false)
                    }
                }
                .overlay(alignment:.bottomLeading) {
                    if mode == .scenes { Text(lab.shotByID[key]?.name ?? "").studioLabel().padding(5) }
                    else if mode == .pair { Text(letter(i)).studioLabel().padding(7) }
                }
        }
    }
}
#endif
