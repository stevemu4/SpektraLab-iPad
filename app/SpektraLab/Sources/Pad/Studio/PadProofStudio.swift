#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import UniformTypeIdentifiers

extension PadStudioStore: Identifiable {}

struct StudioEditorEntry: View {
    let model: AppServices
    let frame: LibraryFrame
    @State private var studio: PadStudioStore?
    var body: some View {
        Button {
            studio = PadStudioStore(model,catalog:model.macLibrary,rows:model.macLibrary.images,editor:frame)
        } label: {
            VStack(spacing:6) {
                Image(systemName:"square.grid.3x3.fill").font(.title2)
                Text("试片").font(.callout.weight(.medium))
            }.frame(minWidth:62,minHeight:70).background(.white.opacity(0.10),in:RoundedRectangle(cornerRadius:14))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("still.studio.editor")
        .fullScreenCover(item:$studio) { PadProofStudio(lab:$0) }
    }
}

struct StudioPill: ButtonStyle {
    var selected = false
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.79)
            .padding(.horizontal,13).frame(minHeight:44)
            .foregroundStyle(selected ? .black : Color(white:0.91))
            .background(selected ? Color(white:0.88) : Color.white.opacity(configuration.isPressed ? 0.21 : 0.085),in:Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
extension View {
    func studioLabel(_ active: Bool = false) -> some View {
        font(.caption.weight(.medium)).lineLimit(1).padding(.horizontal,8).padding(.vertical,4)
            .foregroundStyle(active ? .black : .white)
            .background(active ? Color(white:0.91) : Color.black.opacity(0.73),in:RoundedRectangle(cornerRadius:6))
    }
}
struct StudioButton: View {
    let name: String
    let icon: String
    var on = false
    var perform: () -> Void
    init(_ name: String,_ icon: String,on:Bool = false, perform:@escaping ()->Void) {
        self.name = name; self.icon = icon; self.on = on; self.perform = perform
    }
    var body: some View {
        Button(action:perform) {
            Image(systemName:icon).font(.system(.body,weight:.medium)).frame(width:44,height:44)
                .foregroundStyle(on ? Color.black : Color(white:0.90))
                .background(on ? Color(white:0.88) : .clear,in:Circle())
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name)
    }
}

struct PadProofStudio: View {
    @Bindable var lab: PadStudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var saving: StudioLook?
    @State private var overlay: Sheet?
    @State private var review: StudioPlan?
    @State private var replacement: StudioPlan?
    @State private var confirmFreeze = false
    @State private var filterPicked = false
    @State private var pen = false
    @State private var enlarged = false
    @State private var originalPinned = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    enum Sheet: String,Identifiable { case stocks, presets, adjust, albums, scenarios
        var id: String { rawValue }
    }
    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            ZStack {
                Color(white:lab.route == .fixed ? 0.84 : 0.072).ignoresSafeArea()
                Group {
                    switch lab.route {
                    case .roll: roll(wide:wide)
                    case .grid,.one: studio(wide:wide)
                    case .compare: StudioCompare(lab:lab,scenes:{ overlay = .scenarios },save:save,apply:askBatch)
                    case .story:
                        StudioStory(lab:lab,albums:{overlay = .albums},freeze:{confirmFreeze = true},
                                    recipes:{overlay = .presets},apply:askBatch)
                    case .fixed: StudioFixed(lab:lab)
                    }
                }
                .disabled(lab.processing != nil || lab.opening)
                if let notice = lab.notice {
                    VStack { Spacer(); Text(notice).font(.callout.weight(.medium)).multilineTextAlignment(.center)
                        .padding(.vertical,11).padding(.horizontal,20).foregroundStyle(Color.white)
                        .background(Color.black.opacity(0.92),in:Capsule()).padding(.bottom,84) }
                        .allowsHitTesting(false)
                }
                if let status = lab.processing {
                    Color.black.opacity(0.5).ignoresSafeArea()
                    VStack(spacing:18) {
                        ProgressView().tint(.white)
                        Text(status).monospacedDigit()
                        Button("取消") { if lab.freezing { lab.confirmStop = true } else { lab.worker?.cancel() } }.buttonStyle(StudioPill())
                    }.padding(30).background(Color(white:0.145),in:RoundedRectangle(cornerRadius:24))
                }
            }.foregroundStyle(Color(white:0.90)).tint(Color(white:0.91))
        }
        .safeAreaInset(edge:.top,spacing:0) { LibrarySaveWarning(model:lab.model) }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .animation(reduced ? nil : .easeInOut(duration:0.32),value:lab.route == .fixed)
        .task { lab.finishWrite(); await lab.expand(); lab.findUnfinishedPrint() }
        .onChange(of:lab.model.library.saveFailure) { _,error in if error == nil { lab.finishWrite() } }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in lab.renderer.clear() }
        .onChange(of:lab.route) { _,r in
            enlarged = false
            if r != .one { originalPinned = false }
            if r == .roll { pen = false }
            if r == .story { lab.findUnfinishedPrint() }
        }
        .onChange(of:lab.draft) { _,_ in originalPinned = false }
        .sheet(item:$overlay) { which in
            switch which {
            case .stocks: StudioStocks(lab:lab)
            case .presets: StudioRecipes(lab:lab)
            case .adjust: StudioAdjust(lab:lab)
            case .albums: StudioAlbums(lab:lab)
            case .scenarios: StudioScenes(lab:lab)
            }
        }
        .alert(Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "Still",isPresented:Binding(get:{lab.error != nil},set:{ if !$0 { lab.error = nil } })) {
            Button("知道了",role:.cancel){}
            if !lab.readOnly { Button("重试保存作品") { if lab.model.library.flush() { lab.persist() } } }
        } message:{ Text(lab.error ?? "") }
        .alert("存入配方本",isPresented:Binding(get:{saving != nil},set:{ if !$0 { saving = nil } })) {
            TextField("配方名",text:$newName)
            Button("取消",role:.cancel){}
            Button("存储") {
                if let look = saving {
                    let clean = newName.trimmingCharacters(in:.whitespacesAndNewlines)
                    lab.record.saved.insert(StudioPreset(name:clean.isEmpty ? look.label : String(clean.prefix(40)),look:look),at:0)
                    if lab.persist() { lab.message("配方已保存") }
                }
                saving = nil
            }
        }
        .alert("套用这份配方？",isPresented:Binding(get:{ lab.pendingBatch != nil },set:{ if !$0 { lab.pendingBatch = nil }}),presenting:lab.pendingBatch) { plan in
            Button("取消",role:.cancel){}
            if plan.protected + plan.locked > 0 {
                Button("查看受保护的照片") { review = plan }
            }
            if plan.count > 0 { Button("确认套用") { lab.confirm(plan) } }
        } message: { plan in
            Text("\(plan.look.summary)\n将更改 \(plan.count) 张，跳过锁定 \(plan.locked) 张、已单独调整 \(plan.protected) 张。另有 \(plan.unchanged) 张效果相同，无需更改。")
        }
        .sheet(isPresented:Binding(get:{ review != nil },set:{ if !$0 { review = nil } })) {
            if let plan = review { protectedPhotos(plan) }
        }
        .alert("作品未能保存",isPresented:$lab.confirmExit) {
            Button("重试") { closeStudio() }
            Button("留在这里",role:.cancel){}
            Button("不保存，直接退出",role:.destructive) { dismiss() }
        } message: {
            Text("直接退出会丢失上次保存后尚未存下的圈选、排序和试片。已应用到图库的调整不会因此撤销。")
        }
        .modifier(StudioPrintPrompts(lab:lab))
        .alert("定影为新版本？",isPresented:$confirmFreeze) {
            Button("取消",role:.cancel){}
            Button("开始定影") { lab.freeze() }
        } message: { Text("按当前顺序保存 \(lab.book.order.count) 张已应用的照片、印样和配方。旧版本保留。导出使用全尺寸 JPEG 设置，实际尺寸受设备内存限制。") }
    }
    private func protectedPhotos(_ plan: StudioPlan) -> some View {
        NavigationStack {
            List {
                if !plan.independent.isEmpty {
                    Section("已单独调整") {
                        Button("这些也一起套") {
                            if let next = lab.includingIndependent(plan) { replacement = next }
                            else { review = nil }
                        }
                        .accessibilityIdentifier("still.studio.includeOnce")
                        protectedRows(plan.independent)
                    }
                }
                if !plan.lockedKeys.isEmpty {
                    Section("已锁定") { protectedRows(plan.lockedKeys) }
                }
            }
            .navigationTitle("受保护的照片")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { review = nil } }
                if plan.count > 0 {
                    ToolbarItem(placement:.confirmationAction) {
                        Button("确认套用 \(plan.count) 张") { review = nil; lab.confirm(plan) }
                    }
                }
            }
        }
        .alert("这些也一起套？",isPresented:Binding(get:{ replacement != nil },set:{ if !$0 { replacement = nil } }),
               presenting:replacement) { next in
            Button("取消",role:.cancel) {}
            if next.count > 0 {
                Button("确认套用 \(next.count) 张") { review = nil; lab.confirm(next) }
            }
        } message: { next in
            Text("\(next.look.summary)\n共更改 \(next.count) 张，其中 \(next.replacements) 张单独调整过的照片将替换原来的胶片和曝光。仅本次生效，可用「撤销上次套用」恢复。")
        }
        .preferredColorScheme(.dark)
    }
    private func protectedRows(_ keys:[String]) -> some View {
        ForEach(keys,id:\.self) { key in
            HStack {
                StudioPicture(lab:lab,key:key).frame(width:92,height:68)
                VStack(alignment:.leading) {
                    Text(lab.shotByID[key]?.name ?? lab.record.names[key] ?? "缺片")
                    if let look = lab.look(key) { Text(look.summary).font(.footnote).foregroundStyle(.secondary) }
                }
            }
        }
    }
    func save(_ look:StudioLook) { newName = ""; saving = look }
    func askBatch(_ keys:[String]) { lab.ask(keys,all:false) }
    func closeStudio() {
        if lab.readOnly || lab.persist() { dismiss() }
        else { lab.error = nil; lab.confirmExit = true }
    }
    var closeButton: some View {
        StudioButton("返回图库","xmark") { closeStudio() }
            .accessibilityIdentifier("still.studio.close")
    }
    @ViewBuilder var undo: some View {
        if lab.canUndoBatch {
            StudioButton("撤销上次套用","arrow.uturn.backward.circle") { lab.revert() }
                .accessibilityIdentifier("still.studio.undoBatch")
        }
    }
    func roll(wide:Bool) -> some View {
        let ids = filterPicked ? lab.book.order : lab.rows.map(\.id)
        return VStack(spacing:0) {
            HStack(spacing:8) {
                closeButton
                Text("印样").font(.title3.bold())
                Button("全部 \(lab.rows.count)") { filterPicked = false }.buttonStyle(StudioPill(selected:!filterPicked))
                Button("圈中 \(lab.book.order.count)") { filterPicked = true }.buttonStyle(StudioPill(selected:filterPicked))
                    .accessibilityIdentifier("still.studio.picks")
                Spacer()
                undo
                StudioButton("配方本","book.closed") { overlay = .presets }
                Button { overlay = .albums } label:{ Label(lab.book.name,systemImage:"rectangle.stack").lineLimit(1) }.buttonStyle(StudioPill())
            }.padding(.horizontal,12).frame(height:60)
            if let proof = lab.proof {
                HStack {
                    Text("试印 · " + proof.label).font(.subheadline).lineLimit(1)
                    Spacer()
                    Button("取消试印") { lab.proof = nil }.buttonStyle(StudioPill())
                    if !filterPicked { Button("套到全部" + lab.batchCount(ids,all:true)) { lab.ask(ids,all:true) }.accessibilityIdentifier("still.studio.all").buttonStyle(StudioPill()) }
                    Button("套到圈中" + lab.batchCount(lab.book.order,all:false)) { askBatch(lab.book.order) }.buttonStyle(StudioPill(selected:true))
                        .accessibilityIdentifier("still.studio.batch")
                }.padding(.horizontal,16).padding(.vertical,5)
            }
            if ids.isEmpty {
                ContentUnavailableView("还没有圈选",systemImage:"pencil.and.outline",description:Text("在全部印样中打开红笔，点选要留下的照片。"))
            } else {
                StudioRoll(lab:lab,ids:ids,pen:pen,wide:wide)
            }
            HStack(spacing:8) {
                Button { pen.toggle() } label: { Label("红笔",systemImage:"pencil.tip").foregroundStyle(pen ? .black : StudioRoll.red) }
                    .buttonStyle(StudioPill(selected:pen)).accessibilityIdentifier("still.studio.pen")
                if pen {
                    Text("点按依次圈选、剔除、清除；划过可连续标记。").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Button("试片") { lab.open(lab.current,grid:true) }.buttonStyle(StudioPill())
                        .accessibilityIdentifier("still.studio.try")
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack(spacing:7) {
                            Text("整卷试印").font(.footnote).foregroundStyle(.secondary)
                            ForEach(lab.suggestions) { item in
                                Button(item.name) { lab.proof = lab.proof == item.look ? nil : item.look }
                                    .buttonStyle(StudioPill(selected:lab.proof == item.look))
                            }
                        }
                    }
                }
                Button { lab.route = .story; lab.focusKey = lab.book.order.first ?? "" } label: {
                    Label("作品 \(lab.book.order.count)",systemImage:"book")
                }.buttonStyle(StudioPill(selected:true)).accessibilityIdentifier("still.studio.story")
            }.padding(.horizontal,14).frame(height:64)
        }
    }
    func studio(wide:Bool) -> some View {
        VStack(spacing:0) {
            if !enlarged {
                HStack(spacing:5) {
                    StudioButton("印样","chevron.left") { lab.route = .roll }.accessibilityIdentifier("still.studio.roll")
                    Text(lab.shotByID[lab.current]?.name ?? "").lineLimit(1).truncationMode(.middle).font(.subheadline.weight(.medium))
                    let picked = lab.book.order.contains(lab.current)
                    StudioButton("圈中",picked ? "checkmark.circle.fill":"circle",on:picked) { lab.mark(lab.current,picked ? 0:1) }
                    Spacer()
                    ForEach(lab.candidates.indices,id:\.self) { i in
                        Button(String(["A","B","C","D"][i])) { lab.choose(lab.candidates[i]) }
                            .buttonStyle(StudioPill(selected:lab.candidates[i] == lab.draft))
                            .contextMenu { Button("移除候选",role:.destructive) { lab.record.candidates.remove(at:i); lab.persist() } }
                    }
                    if lab.candidates.count > 1 {
                        Button("比一比") { lab.compareIndices = Array(lab.candidates.indices); lab.updateSamples(); lab.route = .compare }
                            .buttonStyle(StudioPill(selected:true)).accessibilityIdentifier("still.studio.compare")
                    }
                    Spacer()
                    StudioButton("撤销试片","arrow.uturn.backward") { lab.undoLook() }.disabled(lab.history.isEmpty).opacity(lab.history.isEmpty ? 0.32:1)
                    StudioButton("配方本","book.closed") { overlay = .presets }
                    StudioButton("细调","slider.horizontal.3") { overlay = .adjust }.disabled(lab.draft == nil)
                    closeButton
                }.frame(height:56).padding(.horizontal,10)
            }
            StudioCanvas(lab:lab,enlarged:$enlarged,originalPinned:$originalPinned)
            if !enlarged {
                if lab.route == .grid {
                    HStack(spacing:6) {
                        ForEach(StudioDial.allCases,id:\.self) { kind in
                            let can = kind == .stock || (lab.draft != nil && (kind == .light || (lab.draft?.stock?.isPositive != true && (kind == .paper || (lab.draft?.prints == true && !lab.mono)))))
                            Button(kind.rawValue) { lab.dial = kind; lab.mono = lab.draft?.stock?.isMonochrome == true }
                                .buttonStyle(StudioPill(selected:lab.dial == kind)).disabled(!can).opacity(can ? 1:0.34)
                                .accessibilityIdentifier("still.studio.dial.\(kind.rawValue)")
                        }
                        Spacer(minLength:2)
                        if lab.dial != .paper {
                            Menu {
                                ForEach(0..<3,id:\.self) { i in Button(["小步","中步","大步"][i]) { lab.step = i } }
                            } label:{ Text(["小步","中步","大步"][lab.step]).frame(minWidth:44,minHeight:44) }
                        }
                        if lab.dial == .stock {
                            Button(lab.mono ? "彩色":"黑白") { lab.mono.toggle() }.buttonStyle(StudioPill())
                            StudioButton("胶片架","magnifyingglass") { overlay = .stocks }.accessibilityIdentifier("still.studio.shelf")
                        }
                        pin
                        Button("看大图") { lab.route = .one }.buttonStyle(StudioPill(selected:true))
                            .accessibilityIdentifier("still.studio.single")
                    }.padding(.horizontal,14).frame(height:60)
                } else {
                    HStack(spacing:8) {
                        Button { lab.route = .grid } label:{ Label("试片",systemImage:"square.grid.3x3") }.buttonStyle(StudioPill())
                            .accessibilityIdentifier("still.studio.grid")
                        if lab.hasDraft(lab.current) { Text("未应用").font(.caption.bold()).foregroundStyle(.orange).accessibilityIdentifier("still.studio.draft") }
                        Text(originalPinned ? "原片" : lab.draft?.summary ?? "未上胶片").font(.callout.weight(.medium)).lineLimit(2)
                        Spacer(minLength:0)
                        if let draft = lab.draft, !originalPinned {
                            pin
                            StudioButton("保存配方","bookmark") { save(draft) }
                            Button("应用到照片") { lab.apply(draft,keys:[lab.current],batch:false) }.buttonStyle(StudioPill(selected:true))
                                .accessibilityIdentifier("still.studio.use")
                        }
                    }.frame(height:64).padding(.horizontal,14)
                }
            }
        }
    }
    @ViewBuilder var pin: some View {
        if let draft = lab.draft {
            if lab.candidates.count >= 4 {
                Menu("替换候选") {
                    ForEach(0..<4,id:\.self) { i in
                        Button("替换 " + ["A","B","C","D"][i]) { lab.pin(draft,replace:i) }
                    }
                }
            } else {
                Button { lab.pin(draft) } label:{ Label("夹住",systemImage:"paperclip") }
                    .buttonStyle(StudioPill()).accessibilityIdentifier("still.studio.pin")
            }
        }
    }
}

extension PadStudioStore {
    var suggestions: [StudioPreset] { record.saved + Self.houseLooks }
    private static let houseLooks: [StudioPreset] = {
        let neutral = StudioLook(FrameEdit.default.params)
        var sea = neutral.loaded("kodak_portra_400")
        sea.light = 1.0/3; sea.yellow = 0.0625
        var dinner = neutral.loaded("kodak_gold_200")
        dinner.paper = "fujifilm_crystal_archive_typeii"; dinner.light = 1.0/6; dinner.yellow = -0.1875
        var night = neutral.loaded("cinestill_800t")
        night.exposure = 1.0/3
        var bw = neutral.loaded("kodak_tri_x_400")
        bw.chemistry.contrast = 1.2
        let examples = [StudioPreset(name:"海风",look:sea),StudioPreset(name:"晚饭前",look:dinner),
                        StudioPreset(name:"旧明信片",look:neutral.loaded("kodak_kodachrome_64")),
                        StudioPreset(name:"夜车",look:night),StudioPreset(name:"硬黑白",look:bw)]
        return examples.filter { $0.look.stock != nil }
    }()
}

private struct StudioRects: PreferenceKey {
    static var defaultValue: [String:CGRect] { [:] }
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]) { value.merge(nextValue(),uniquingKeysWith:{ _,n in n }) }
}
struct StudioRoll: View {
    let lab: PadStudioStore
    let ids: [String]
    let pen: Bool
    let wide: Bool
    static let red = Color(red:1,green:0.32,blue:0.23)
    @State private var boxes: [String:CGRect] = [:]
    @State private var touched: Set<String> = []
    @State private var mark = 0
    var body: some View {
        ScrollView {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:wide ? 6:4),spacing:10) {
                ForEach(Array(ids.enumerated()),id:\.element) { n,key in
                    let picked = lab.book.order.contains(key)
                    let crossed = lab.book.rejected.contains(key)
                    VStack(spacing:3) {
                        HStack {
                            Text(String(format:"▸ %02d",n+1)).monospacedDigit()
                            Spacer()
                            if lab.hasDraft(key) { Circle().fill(.orange).frame(width:7,height:7).accessibilityLabel("未应用") }
                            if lab.book.locked.contains(key) { Image(systemName:"lock.fill") }
                            Text((lab.proof.flatMap { lab.target(key,$0) } ?? lab.look(key))?.name ?? "").lineLimit(1)
                        }.font(.caption2).foregroundStyle(Color(white:0.73))
                        Color(white:0.108).aspectRatio(1.5,contentMode:.fit)
                            .overlay {
                                StudioPicture(lab:lab,key:key,look:crossed ? nil : lab.proof.flatMap { lab.target(key,$0) })
                                    .opacity(crossed ? 0.40 : 1)
                            }
                            .overlay {
                                if picked {
                                    Ellipse().stroke(Self.red,lineWidth:3).padding(5).rotationEffect(.degrees(-5))
                                } else if crossed {
                                    Image(systemName:"xmark").font(.largeTitle).foregroundStyle(Self.red)
                                }
                            }.clipped()
                    }
                    .background(GeometryReader { proxy in Color.clear.preference(key:StudioRects.self,value:[key:proxy.frame(in:.named("still.paper"))]) })
                    .contentShape(Rectangle())
                    .onTapGesture { if !pen { lab.open(key) } }
                    .accessibilityElement(children:.ignore).accessibilityAddTraits(.isButton)
                    .accessibilityLabel((lab.shotByID[key]?.name ?? "缺片") + (picked ? " 已圈中" : crossed ? " 已剔除":""))
                    .accessibilityIdentifier("still.studio.photo.\(n)")
                    .accessibilityAction { if pen { lab.mark(key,picked ? -1 : crossed ? 0:1) } else { lab.open(key) } }
                }
            }.padding(.horizontal,14).padding(.bottom,10)
        }
        .coordinateSpace(name:"still.paper")
        .onPreferenceChange(StudioRects.self) { boxes = $0 }
        .scrollDisabled(pen)
        .simultaneousGesture(DragGesture(minimumDistance:0,coordinateSpace:.named("still.paper"))
            .onChanged { event in
                guard pen, let key = boxes.first(where:{$0.value.contains(event.location)})?.key, !touched.contains(key) else { return }
                if touched.isEmpty { mark = lab.book.order.contains(key) ? -1 : lab.book.rejected.contains(key) ? 0:1 }
                touched.insert(key); lab.mark(key,mark)
            }.onEnded { _ in touched.removeAll() },isEnabled:pen)
    }
}
#endif
