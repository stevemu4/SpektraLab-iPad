#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct StudioStocks: View {
    @Bindable var lab: PadStudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var section = "全部"
    var stocks: [Stock] {
        let c = StockCatalog.shared
        let list = section == "最近" ? lab.record.recent.compactMap { c.stock($0) } : c.films
        return list.filter { s in
            if !query.isEmpty && !s.name.localizedCaseInsensitiveContains(query) && !s.shortName.localizedCaseInsensitiveContains(query) { return false }
            switch section {
            case "收藏": return c.isFavourite(s.id)
            case "黑白": return s.isMonochrome
            case "正片": return s.isPositive
            case "彩负": return !s.isPositive && !s.isMonochrome && !s.isCine
            case "电影": return s.isCine
            default: return true
            }
        }
    }
    var body: some View {
        NavigationStack {
            VStack {
                Picker("分类",selection:$section) {
                    ForEach(["全部","最近","收藏","彩负","正片","电影","黑白"],id:\.self) { Text($0) }
                }.pickerStyle(.segmented).padding(.horizontal)
                let films = stocks
                if films.isEmpty { ContentUnavailableView("没有符合条件的胶片",systemImage:"magnifyingglass") }
                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:176),spacing:12)],spacing:14) {
                        ForEach(films) { stock in
                            let look = (lab.draft ?? lab.base).loaded(stock.id)
                            VStack(spacing:3) {
                                Button {
                                    lab.choose(look); lab.dial = .stock; lab.route = .grid; dismiss()
                                } label: {
                                    StudioPicture(lab:lab,key:lab.current,look:look).aspectRatio(1.5,contentMode:.fit)
                                        .background(Color(white:0.115)).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityLabel(stock.name)
                                    .accessibilityIdentifier("still.studio.stock."+stock.id)
                                HStack {
                                    Text(stock.shortName).lineLimit(2).font(.callout.weight(.medium))
                                    Spacer(minLength:0)
                                    let c = StockCatalog.shared
                                    let star = c.isFavourite(stock.id)
                                    StudioButton("收藏",star ? "star.fill":"star") { c.setFavourite(stock.id,!star) }
                                }
                            }
                        }
                    }.padding()
                }
            }.navigationTitle("胶片架 · \(stocks.count)").navigationBarTitleDisplayMode(.inline)
            .searchable(text:$query,prompt:"按品牌或胶片名搜索")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成"){ dismiss() } } }
        }.preferredColorScheme(.dark)
    }
}

struct StudioRecipes: View {
    @Bindable var lab: PadStudioStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                ForEach(lab.suggestions) { item in
                    Button {
                        if lab.route == .one || lab.route == .grid { lab.choose(item.look) }
                        else { lab.proof = item.look }
                        dismiss()
                    } label: {
                        HStack(spacing:16) {
                            if !lab.current.isEmpty { StudioPicture(lab:lab,key:lab.current,look:item.look).frame(width:124,height:82) }
                            VStack(alignment:.leading,spacing:4) {
                                Text(item.name).font(.headline)
                                Text(item.look.summary).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("试印").font(.callout)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .swipeActions {
                        if lab.record.saved.contains(where:{$0.id == item.id}) {
                            Button("删除",role:.destructive) { lab.record.saved.removeAll { $0.id == item.id }; lab.persist() }
                        }
                    }
                }
            }.navigationTitle("配方本")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } } }
        }.preferredColorScheme(.dark)
    }
}

struct StudioAdjust: View {
    let lab: PadStudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var look: StudioLook
    init(lab:PadStudioStore) { self.lab = lab; _look = State(initialValue:lab.draft ?? lab.base) }
    var body: some View {
        NavigationStack {
            VStack(spacing:0) {
                StudioPicture(lab:lab,key:lab.current,look:look,fullFrame:true).frame(minHeight:120,maxHeight:300)
                Form {
                    Section {
                        slider("胶片曝光",$look.exposure,-4...4)
                        if look.prints {
                            slider("印放亮度",$look.light,-3...3)
                            slider("相纸反差",$look.chemistry.contrast,0.5...2)
                            if look.stock?.isMonochrome != true {
                                slider("黄滤色",$look.yellow,-1...1)
                                slider("品红滤色",$look.magenta,-1...1)
                            }
                            slider("高光",$look.chemistry.highlights,0.5...2)
                            slider("阴影",$look.chemistry.shadows,0.5...2)
                            slider("显影液疲劳",$look.chemistry.exhaustion,0...1)
                        }
                        Toggle("颗粒",isOn:$look.grain)
                        Toggle("光晕",isOn:$look.halo)
                    } footer: { Text("这些设置只在试片里改变，回到大图点「应用到照片」才会写入。") }
                }
            }.navigationTitle(look.label).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("保留试片") { lab.choose(look); dismiss() } }
            }
        }.preferredColorScheme(.dark)
    }
    func slider(_ label:String,_ binding: Binding<Double>,_ range:ClosedRange<Double>) -> some View {
        HStack {
            Text(label).frame(width:98,alignment:.leading)
            Slider(value:binding,in:range,step:0.01).accessibilityLabel(label)
            Text(String(format:"%.2f",binding.wrappedValue)).monospacedDigit().frame(width:60)
        }
    }
}

struct StudioAlbums: View {
    let lab: PadStudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var jobs: [StudioPrintArchive.Job] = []
    @State private var removal: Removal?
    @State private var resume: StudioPrint?
    @State private var checkBook = false
    @State private var failure: String?

    private struct Removal: Identifiable {
        let id:UUID
        let title:String
        let complete:Bool
    }

    var body: some View {
        NavigationStack {
            List {
                if !jobs.isEmpty {
                    Section("未完成的定影") {
                        ForEach(jobs) { job in
                            HStack(spacing:16) {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(job.title)
                                    if job.item != nil {
                                        Text(job.remaining == 0 ? "等待装订" : "还差 \(job.remaining) 张")
                                            .font(.footnote).foregroundStyle(.secondary)
                                    } else {
                                        Text("已保留文件，不影响其他作品。").font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if let item = job.item {
                                    Button("接着做") { resume = item; dismiss() }
                                        .buttonStyle(.bordered).disabled(lab.readOnly)
                                        .accessibilityIdentifier("still.studio.resume."+job.id.uuidString)
                                }
                                deleteButton(Removal(id:job.id,title:job.title,complete:false))
                            }
                        }
                    }
                }
                Section("草稿") {
                    ForEach(Array(lab.record.books.enumerated()),id:\.element.id) { i,b in
                        Button {
                            checkBook = lab.route == .story && !b.order.isEmpty && lab.book.id != b.id
                            lab.record.active = i; lab.proof = nil; lab.focusKey = b.order.first ?? ""
                            lab.route = b.order.isEmpty ? .roll:.story
                            if !lab.readOnly { lab.persist() }
                            dismiss()
                        } label:{
                            HStack {
                                Image(systemName:b.id == lab.book.id ? "checkmark.circle.fill":"book")
                                Text(b.name); Spacer(); Text("\(b.order.count) 张").foregroundStyle(.secondary)
                            }.frame(minHeight:44)
                        }
                    }
                    Button { lab.newBook();lab.route = .roll;dismiss() } label:{ Label("新建作品",systemImage:"plus") }
                        .disabled(lab.readOnly)
                }
                Section("所有定影版本") {
                    if lab.record.versions.isEmpty { Text("定影后，会在这里保留每一个版本。").foregroundStyle(.secondary) }
                    ForEach(lab.record.versions.reversed()) { v in
                        HStack(spacing:16) {
                            Button {
                                lab.openPrintBook(v.book)
                                lab.selectedEdition = v.id; lab.route = .fixed; dismiss()
                            } label:{
                                HStack {
                                    Text(v.book.name); Text("第 \(v.index) 版"); Spacer()
                                    Text(v.date,style:.date).foregroundStyle(.secondary)
                                }.frame(minHeight:44).contentShape(Rectangle())
                            }.buttonStyle(.borderless)
                            deleteButton(Removal(id:v.id,title:"\(v.book.name) · 第 \(v.index) 版",complete:true))
                        }
                    }
                }
            }.navigationTitle("我的作品")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } } }
            .onAppear { jobs = lab.printJobs() }
            .alert("删除「\(removal?.title ?? "")」？",isPresented:Binding(get:{ removal != nil },
                    set:{ if !$0 { removal = nil } }),presenting:removal) { item in
                Button("保留",role:.cancel){}
                Button(item.complete ? "删除此版本" : "删除进度",role:.destructive) {
                    if lab.removePrint(item.id,completed:item.complete) {
                        jobs = lab.printJobs()
                    } else {
                        failure = lab.error ?? "未能删除，请稍后再试。"
                        lab.error = nil
                    }
                }
            } message: { item in
                Text(item.complete ? "将永久删除此版本的成片、印样和画册。原片、草稿和其他版本不受影响。"
                     : "将删除这次未完成的定影及其成片。原片、草稿和已完成的版本不受影响。")
            }
            .alert("未能删除",isPresented:Binding(get:{ failure != nil },set:{ if !$0 { failure = nil } })) {
                Button("知道了",role:.cancel){}
            } message: { Text(failure ?? "") }
        }.preferredColorScheme(.dark)
        .onDisappear {
            if let resume { lab.freeze(resuming:resume) }
            else if checkBook { lab.findUnfinishedPrint() }
        }
    }

    private func deleteButton(_ item:Removal) -> some View {
        Button(role:.destructive) { removal = item } label: {
            Image(systemName:"trash").frame(minWidth:44,minHeight:44)
        }.buttonStyle(.borderless).disabled(lab.readOnly)
        .accessibilityLabel("删除「\(item.title)」")
        .accessibilityIdentifier("still.studio.remove."+item.id.uuidString)
    }
}

struct StudioScenes: View {
    let lab: PadStudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var position = 0
    var body: some View {
        NavigationStack {
            VStack {
                Picker("替换第几张",selection:$position) {
                    ForEach(lab.sampleKeys.indices,id:\.self) { i in Text("第 \(i+1) 张").tag(i) }
                }.pickerStyle(.segmented).padding(.horizontal)
                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:160))]) {
                        ForEach(lab.rows) { row in
                            Button {
                                if let old = lab.sampleKeys.firstIndex(of:row.id) { lab.sampleKeys.swapAt(old,position) }
                                else if lab.sampleKeys.indices.contains(position) { lab.sampleKeys[position] = row.id }
                            } label: {
                                StudioPicture(lab:lab,key:row.id).aspectRatio(1.5,contentMode:.fit)
                                    .overlay(alignment:.topLeading) {
                                        if let i = lab.sampleKeys.firstIndex(of:row.id) { Text("\(i+1)").studioLabel(true) }
                                    }
                            }.buttonStyle(.plain).accessibilityLabel(row.name)
                        }
                    }.padding()
                }
            }.navigationTitle("选三张代表照片")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } } }
        }.preferredColorScheme(.dark)
    }
}
#endif
