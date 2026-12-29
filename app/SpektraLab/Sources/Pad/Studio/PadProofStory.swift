#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import UniformTypeIdentifiers
import ImageIO

struct StudioSpread: Identifiable {
    var id:String
    var style:StudioLayout
    var keys:[String]
    // Identical boxes for the editable mock-up, frozen version and PDF.
    func boxes(in size:CGSize) -> [CGRect] {
        let w = size.width, h = size.height, space = w*0.039
        let full = CGRect(origin:.zero,size:size)
        let left = CGRect(x:space,y:space,width:w/2-2*space,height:h-2*space)
        let right = left.offsetBy(dx:w/2,dy:0)
        switch style {
        case .full: return [full]
        case .white: return [right]
        case .pair: return [left,right]
        case .trio:
            var top = right
            top.size.height = (right.height-space/2)/2
            return [left,top,top.offsetBy(dx:0,dy:top.height+space/2)]
        }
    }
    static func pages(_ b:StudioBook)->[StudioSpread] {
        var i = 0, pages:[StudioSpread] = []
        while i < b.order.count {
            let key = b.order[i]
            var style = b.layouts[key] ?? (i == 0 ? .full : .pair)
            if style.slots > b.order.count-i { style = b.order.count-i == 2 ? .pair : .white }
            let keys = Array(b.order[i..<(i+style.slots)])
            pages.append(.init(id:key,style:style,keys:keys)); i += style.slots
        }
        return pages
    }
}

struct StudioStory: View {
    @Bindable var lab: PadStudioStore
    let albums: ()->Void
    let freeze: ()->Void
    let recipes: ()->Void
    let apply: ([String])->Void
    @State private var tones: [String:Double] = [:]
    @State private var ink: [String:Color] = [:]
    @State private var presenting = false
    @State private var moving: String?
    var pages: [StudioSpread] { StudioSpread.pages(lab.book) }
    var order: [String] { lab.book.order }
    var selection: String { order.contains(lab.focusKey) ? lab.focusKey : (order.first ?? "") }
    var index: Int { order.firstIndex(of:selection) ?? 0 }
    var position: Int { pages.firstIndex(where:{ $0.keys.contains(selection) }) ?? 0 }
    var missing: Int { order.filter { lab.shotByID[$0] == nil || lab.shotByID[$0]?.row?.isOffline == true }.count }
    func preview(_ key:String)->StudioLook? {
        lab.proof.flatMap { lab.target(key,$0) } ?? lab.look(key)
    }
    var body: some View {
        VStack(spacing:4) {
            HStack(spacing:6) {
                StudioButton("返回印样","chevron.left") { lab.route = .roll }.accessibilityIdentifier("still.studio.toRoll")
                StudioButton("所有作品","books.vertical") { albums() }.accessibilityIdentifier("still.studio.albums")
                TextField("作品名",text:Binding(get:{lab.book.name},set:{lab.book.name = String($0.prefix(42))}))
                    .font(.title3.bold()).frame(maxWidth:270,minHeight:44).onSubmit { lab.persist() }
                    .accessibilityIdentifier("still.studio.title")
                Text("\(order.count) 张").font(.callout).foregroundStyle(.secondary)
                Spacer()
                if lab.canUndoBatch { StudioButton("撤销套用","arrow.uturn.backward.circle"){ lab.revert() }.accessibilityIdentifier("still.studio.undoBatch") }
                if !lab.editions.isEmpty {
                    Button("版本 \(lab.editions.count)") { albums() }.buttonStyle(StudioPill())
                }
                StudioButton("放映","play.fill") { presenting = true }.disabled(order.isEmpty)
                Button("定影") { freeze() }.buttonStyle(StudioPill(selected:true))
                    .disabled(order.isEmpty || missing > 0 || lab.proof != nil)
                    .opacity(order.isEmpty || missing > 0 || lab.proof != nil ? 0.4:1).accessibilityIdentifier("still.studio.freeze")
            }.padding(.horizontal,12).frame(height:58)
            if order.isEmpty {
                ContentUnavailableView {
                    Label("先圈出喜欢的照片",systemImage:"book")
                } description: { Text("张数由你决定。回印样页打开红笔，或在图库多选后点编排。") }
                actions: { Button("去圈片") { lab.route = .roll }.buttonStyle(StudioPill(selected:true)) }
            } else {
                if missing > 0 { Text("当前范围缺 \(missing) 张照片。请从原图库的全部照片进入，确认后再定影。").font(.footnote).foregroundStyle(.orange) }
                GeometryReader { geo in
                    let wide = geo.size.width > geo.size.height
                    let item: StudioSpread? = pages.indices.contains(position) ? pages[position] : nil
                    if let item {
                        if wide {
                            HStack(spacing:18) {
                                spread(item)
                                ScrollView { inspector(item) }.frame(width:min(300,geo.size.width*0.32))
                            }
                        } else {
                            VStack(spacing:8) {
                                spread(item)
                                ScrollView { inspector(item) }.frame(height:min(236,geo.size.height*0.42))
                            }
                        }
                    }
                }.padding(.horizontal,16)
                sequence
                HStack(spacing:8) {
                    StudioButton("配方本","book.closed") { recipes() }
                    if let q = lab.proof {
                        Text("试印 · " + q.label).font(.footnote).lineLimit(1)
                        Spacer()
                        Button("取消") { lab.proof = nil }.buttonStyle(StudioPill())
                        Button("套到整组") { apply(order) }.buttonStyle(StudioPill(selected:true))
                            .accessibilityIdentifier("still.studio.storyApply")
                    } else {
                        Text("整组试印").font(.footnote).foregroundStyle(.secondary)
                        ScrollView(.horizontal,showsIndicators:false) {
                            HStack {
                                ForEach(lab.suggestions) { item in
                                    Button(item.name) { lab.proof = item.look }.buttonStyle(StudioPill(selected:lab.book.base == item.look))
                                }
                            }
                        }
                    }
                }.frame(height:54).padding(.horizontal,14)
            }
        }
        .onDisappear { if !lab.readOnly { lab.persist() } }
        .fullScreenCover(isPresented:$presenting) { StudioShow(lab:lab,keys:order,files:[]) }
    }

    func photo(_ key:String) -> some View {
        StudioPicture(lab:lab,key:key,look:preview(key))
            .aspectRatio(lab.frame(key).map { CGFloat($0.displayAspect) },contentMode:.fit).contentShape(Rectangle())
            .onTapGesture { lab.focusKey = key }
    }
    func spread(_ page:StudioSpread) -> some View {
        Color(white:0.845).aspectRatio(1.5,contentMode:.fit)
            .overlay {
                GeometryReader { g in
                    let boxes = page.boxes(in:g.size)
                    ForEach(page.keys.indices,id:\.self) { i in
                        let box = boxes[i]
                        photo(page.keys[i]).frame(width:box.width,height:box.height)
                            .position(x:box.midX,y:box.midY)
                    }
                }
                LinearGradient(colors:[.clear,.black.opacity(0.13),.white.opacity(0.04),.clear],startPoint:.leading,endPoint:.trailing)
                    .frame(width:22).allowsHitTesting(false)
            }
            .clipped().frame(maxWidth:.infinity,maxHeight:.infinity)
            .gesture(DragGesture(minimumDistance:38).onEnded { v in
                if abs(v.translation.width)>abs(v.translation.height) { turn(v.translation.width < 0 ? 1:-1) }
            })
    }
    func turn(_ n:Int) {
        let i = position+n
        if pages.indices.contains(i) { lab.focusKey = pages[i].id }
    }
    func inspector(_ page:StudioSpread) -> some View {
        let key = selection
        let isLocked = lab.book.locked.contains(key)
        let keep = lab.book.adjusted.contains(key)
        return VStack(alignment:.leading,spacing:9) {
            HStack {
                StudioButton("上一页","chevron.left"){turn(-1)}.opacity(position == 0 ? 0.35:1)
                Spacer()
                Text("跨页 \(position+1) / \(pages.count)").monospacedDigit().font(.subheadline)
                Spacer()
                StudioButton("下一页","chevron.right"){turn(1)}.opacity(position+1 == pages.count ? 0.35:1)
            }
            Picker("版式",selection:Binding(get:{page.style},set:{ value in
                lab.book.layouts[page.id] = value; lab.focusKey = page.id; lab.persist()
            })) {
                ForEach(StudioLayout.allCases,id:\.self) { style in
                    Text(style.rawValue).tag(style)
                        .disabled((order.firstIndex(of:page.id) ?? 0) + style.slots > order.count)
                }
            }.pickerStyle(.segmented)
            Text(String(format:"%02d   ",index+1)+(lab.shotByID[key]?.name ?? lab.record.names[key] ?? "缺片"))
                .font(.headline).lineLimit(1).padding(.top,5)
            Text(preview(key)?.summary ?? "未上胶片").font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            HStack(spacing:6) {
                StudioButton("锁定整张",isLocked ? "lock.fill":"lock.open",on:isLocked) {
                    if isLocked { lab.book.locked.remove(key) }
                    else { lab.book.locked.insert(key); lab.book.adjusted.remove(key) }
                    lab.persist()
                }.accessibilityIdentifier("still.studio.lock")
                Menu {
                    Button("跟随整组") { lab.book.locked.remove(key);lab.book.adjusted.remove(key);lab.persist() }
                    Button("保留明暗与色偏") { lab.book.locked.remove(key);lab.book.adjusted.insert(key);lab.persist() }
                        .disabled(lab.book.base == nil || lab.look(key) == nil)
                    Button("锁定整张") { lab.book.locked.insert(key);lab.book.adjusted.remove(key);lab.persist() }
                } label: { Text(isLocked ? "已锁定" : keep ? "保留微调":"跟随整组").font(.callout).frame(minHeight:44) }
                Spacer()
                Button("单独调") { lab.proof = nil; lab.open(key,grid:true) }.buttonStyle(StudioPill())
            }
            HStack(spacing:1) {
                StudioButton("前移","arrow.left"){lab.reorder(key,to:index-1)}.disabled(index == 0)
                    .accessibilityIdentifier("still.studio.earlier")
                StudioButton("后移","arrow.right"){lab.reorder(key,to:index+1)}.disabled(index+1 == order.count)
                    .accessibilityIdentifier("still.studio.later")
                StudioButton("撤销排序","arrow.uturn.backward"){lab.undoOrder()}.disabled(!lab.canUndoOrder)
                Spacer()
                Menu {
                    Button("设为首张"){lab.reorder(key,to:0)}
                    Button("设为尾张"){lab.reorder(key,to:order.count-1)}
                    Button("移出作品",role:.destructive){lab.mark(key,0)}
                } label:{Image(systemName:"ellipsis").frame(width:44,height:44)}
            }
            Divider()
            Text("节奏").font(.subheadline.bold())
            Text(rhythm).font(.footnote).foregroundStyle(.secondary)
        }.padding(.horizontal,4)
    }
    var rhythm: String {
        if order.count >= 3 {
            for i in 2..<order.count {
                let t = order[(i-2)...i].compactMap { tones[$0] }
                if t.count == 3, (t.max() ?? 1)-(t.min() ?? 0) < 0.07 {
                    return "第 \(i-1) 至 \(i+1) 张亮度相近。试试插一张明暗不同的画面。"
                }
            }
        }
        return "圆点越高，画面越亮。拖动下方印样调整顺序。"
    }
    var sequence: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal,showsIndicators:false) {
                LazyHStack(spacing:6) {
                    ForEach(Array(order.enumerated()),id:\.element) { n,key in
                        VStack(spacing:4) {
                            Circle().fill(ink[key] ?? Color(white:0.68)).frame(width:10,height:10)
                                .offset(y:CGFloat(0.5-(tones[key] ?? 0.5))*30).frame(height:38)
                            StudioPicture(lab:lab,key:key,look:preview(key),stats:{ t,c in tones[key] = t; ink[key] = c })
                                .frame(width:89,height:65).background(Color(white:0.12))
                                .overlay(alignment:.topLeading) { Text("\(n+1)").studioLabel() }
                                .overlay(alignment:.bottomTrailing) {
                                    if lab.book.locked.contains(key) { Image(systemName:"lock.fill").studioLabel(true) }
                                }
                                .overlay { Rectangle().strokeBorder(selection == key ? .white : .clear,lineWidth:2) }
                        }.contentShape(Rectangle()).id(key)
                            .onTapGesture { lab.focusKey = key }
                            .accessibilityElement(children:.ignore).accessibilityLabel("第 \(n+1) 张 \(lab.shotByID[key]?.name ?? "缺片")")
                            .accessibilityIdentifier("still.studio.item.\(n)").accessibilityAddTraits(.isButton)
                            .accessibilityAction { lab.focusKey = key }
                            .onDrag { moving = key; return NSItemProvider(object:key as NSString) }
                            .onDrop(of:[UTType.text],isTargeted:nil) { _ in
                                guard let source = moving else { return false }
                                lab.reorder(source,to:n); moving = nil; return true
                            }
                    }
                }
            }.padding(.horizontal,14).frame(height:112)
            .onChange(of:selection) { _,name in reader.scrollTo(name,anchor:.center) }
        }
    }
}

struct StudioFixed: View {
    let lab: PadStudioStore
    @State private var slide = false
    @State private var page = 0
    var body: some View {
        if let v = lab.record.versions.first(where:{$0.id == lab.selectedEdition}) {
            let folder = lab.directory(v)
            let urls = v.files.map { folder.appendingPathComponent($0) }
            let pages = StudioSpread.pages(v.book)
            let pdf = folder.appendingPathComponent("Still.pdf")
            VStack(spacing:22) {
                HStack(spacing:12) {
                    VStack(alignment:.leading) {
                        Text(v.book.name).font(.title2.bold()).lineLimit(1)
                        Text("第 \(v.index) 版 · \(urls.count) 张 · \(v.date.formatted(date:.abbreviated,time:.omitted))").font(.footnote)
                    }
                    Spacer()
                    Button("关灯再改") { lab.route = .story }.accessibilityIdentifier("still.studio.backToBook")
                    Button("放映") { slide = true }
                    Menu {
                        ShareLink(item:folder.appendingPathComponent("Contact.jpg")) { Label("存印样页",systemImage:"square.grid.3x3") }
                        if FileManager.default.fileExists(atPath:pdf.path) {
                            ShareLink(item:pdf) { Label(L("Export \(pdf.pathExtension.uppercased())"),systemImage:"book.closed") }
                        }
                    } label: { Label("画册",systemImage:"square.and.arrow.up").frame(minHeight:44) }
                    ShareLink(items:urls) { Text("导出全组") }.buttonStyle(.borderedProminent).tint(.black).foregroundStyle(.white)
                }.frame(minHeight:54)
                TabView(selection:$page) {
                    ForEach(pages.indices,id:\.self) { i in
                        let spread = pages[i]
                        Color(white:0.965).aspectRatio(1.5,contentMode:.fit)
                            .overlay {
                                GeometryReader { g in
                                    let boxes = spread.boxes(in:g.size)
                                    ForEach(spread.keys.indices,id:\.self) { n in
                                        if let k = v.book.order.firstIndex(of:spread.keys[n]), urls.indices.contains(k) {
                                            let box = boxes[n]
                                            StudioFileImage(url:urls[k],edge:1650)
                                                .frame(width:box.width,height:box.height)
                                                .position(x:box.midX,y:box.midY)
                                                .accessibilityIdentifier("still.studio.print")
                                        }
                                    }
                                }
                                Rectangle().fill(.black.opacity(0.055)).frame(width:1)
                            }.shadow(color:.black.opacity(0.18),radius:7,x:0,y:4).padding(10).tag(i)
                    }
                }.tabViewStyle(.page(indexDisplayMode:.never))
                HStack(spacing:24) {
                    Button { page = max(0,page-1) } label: { Image(systemName:"chevron.left").frame(width:44,height:44) }.disabled(page == 0)
                    Text("\(page+1) / \(pages.count)").monospacedDigit()
                    Button { page = min(pages.count-1,page+1) } label: { Image(systemName:"chevron.right").frame(width:44,height:44) }.disabled(page+1 >= pages.count)
                }
            }.foregroundStyle(Color(white:0.12)).tint(Color(white:0.12)).padding(24)
            .fullScreenCover(isPresented:$slide) { StudioShow(lab:lab,keys:[],files:urls) }
        }
    }
}
struct StudioShow: View {
    let lab:PadStudioStore
    let keys:[String]
    let files:[URL]
    @Environment(\.dismiss) var dismiss
    var body:some View {
        ZStack(alignment:.topTrailing) {
            Color.black.ignoresSafeArea()
            TabView {
                ForEach(keys,id:\.self) { key in StudioPicture(lab:lab,key:key,look:lab.look(key)) }
                ForEach(files,id:\.self) { url in StudioFileImage(url:url,edge:2350) }
            }.tabViewStyle(.page)
            StudioButton("关闭放映","xmark") { dismiss() }.background(.black.opacity(0.6),in:Circle()).padding()
        }.preferredColorScheme(.dark)
    }
}
#endif
