#if !targetEnvironment(macCatalyst)
import SwiftUI

enum PadEditorTool: String {
    case film, adjust, advanced
}

enum PadAdvancedTool: String, CaseIterable {
    case layers, format, decode, darkroom, adjustments, histogram

    var title: String {
        switch self {
        case .layers: L("Layers and Masks")
        case .format: L("Format and Film Edge")
        case .decode: L("Decode")
        case .darkroom: L("Darkroom")
        case .adjustments: L("Fine Adjustments")
        case .histogram: L("Histogram")
        }
    }

    var symbol: String {
        switch self {
        case .layers: "square.3.layers.3d"
        case .format: "aspectratio"
        case .decode: "camera.aperture"
        case .darkroom: "lightbulb"
        case .adjustments: "slider.horizontal.3"
        case .histogram: "chart.bar.xaxis"
        }
    }

    var detail: String {
        let terms: [String] = switch self {
        case .layers: [L("Subject"), L("Background"), L("Watermark")]
        case .format: [L("Film Edge"), L("Grain"), L("Halation")]
        case .decode: [L("White Balance"), L("High Dynamic Range")]
        case .darkroom: [L("Enlarger"), L("Effects")]
        case .adjustments: [AdjustTool.curve.title, AdjustTool.hsl.title, AdjustTool.lens.title]
        case .histogram: ["RGB", "HDR"]
        }
        return terms.joined(separator: " · ")
    }

}

extension DevelopWorkspace {
    var touchEditor: some View {
        let aspect = CGFloat(DevelopedFrameView.shownAspect(frame: frame, edit: session.edit, model: model,
                                                           developed: session.developed))
        return PadEditorArrangement(mode: touchMode, advancedIndex: touchMode == .advanced && touchAdvanced == nil,
                                    detailHeight: shortInspectorHeight, focused: touchFocused) {
            GeometryReader { geo in
                let fitted = min(geo.size.width, geo.size.height * max(aspect, 0.05))
                let hasGutter = (geo.size.width - fitted) / 2 >= 80
                let bottomRail = !touchFocused && !hasGutter
                VStack(spacing: 0) {
                    OwnReads { canvas(cropping: nil, arranging: LayersStage.shared.arranging(frame.id)) }
                        .id(frame.id)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("ipad.editor.canvas")
                        .overlay(alignment: .leading) {
                            if !touchFocused && hasGutter { rail(vertical: true).padding(.leading, 10) }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if !bottomRail { touchFocusButton.padding(8) }
                        }
                        .overlay(alignment: .top) {
                            OwnReads {
                                if status.busy {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small)
                                        Text(status.text).font(.caption).lineLimit(1)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .padGlass(in: Capsule()).padding(6).allowsHitTesting(false)
                                }
                            }
                        }
                    if bottomRail {
                        HStack {
                            rail(vertical: false)
                            Spacer()
                            touchFocusButton
                        }
                        .padding(.horizontal, 10).padding(.vertical, 4)
                    }
                }
            }
        } panel: { side in
            switch touchMode {
            case .film:
                if let stockStrip {
                    PadStockTray(session: session, strip: stockStrip, frameID: frame.id, browser: touchStockBrowser,
                                 side: side, showEdit: { original = false })
                        .id(frame.id.uuidString + (side ? ".grid" : ".strip"))
                } else {
                    ScrollView { FilmPanel(session: session, pro: false, includesPaper: true) }
                        .frame(maxHeight: 200)
                }
            case .adjust:
                VStack(spacing: 0) {
                    PadAdjustmentTray(session: session, control: $touchAdjustment, side: side, showEdit: { original = false })
                    Button {
                        touchMode = .advanced
                        selectAdvanced(.adjustments)
                    } label: {
                        HStack { Text(PadAdvancedTool.adjustments.detail); Spacer(); Image(systemName: "chevron.forward") }
                            .font(.subheadline).padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("ipad.editor.fullAdjustments")
                }
            case .advanced: advancedTools
            }
        } tools: { opened in
            touchDock(opened: opened)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .preference(key: PadEditorFocusPreference.self, value: touchFocused)
        .onChange(of: frame.id) { _, _ in
            touchFocused = false
            touchRailHeld = false
            touchAdvanced = nil
            touchStockBrowser = PadStockBrowser()
        }
        .onDisappear { touchRailHeld = false }
        .onChange(of: LayersStage.shared.arranging(frame.id)) { _, pick in
            if pick != nil { touchMode = .advanced; touchAdvanced = .layers; touchFocused = false }
        }
        .layerSheets(session: session, frame: frame)
    }

    private var shortInspectorHeight: CGFloat? {
        guard touchMode == .advanced else { return nil }
        switch touchAdvanced {
        case .histogram:
            return 50 + HistogramPanel.height()
        case .layers where session.layerPick == .film && LayersStage.shared.arranging(frame.id) == nil:
            return 50 + LayersPanel.height(session.layerPiece, session: session)
        default:
            return nil
        }
    }

    private func rail(vertical: Bool) -> some View {
        PadThumbRail(vertical: vertical, session: session, comparing: $comparing, original: $original,
                     holding: $touchRailHeld, compareEnabled: hasOriginal)
    }

    private var touchFocusButton: some View {
        Button {
            withAnimation(motion) { touchFocused.toggle() }
        } label: {
            Image(systemName: touchFocused ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.body.weight(.medium)).frame(width: 46, height: 46).contentShape(Circle())
        }
        .padGlass(in: Circle(), interactive: true)
        .foregroundStyle(Theme.text)
        .accessibilityLabel(touchFocused ? L("Done") : L("Full Screen"))
        .accessibilityAddTraits(touchFocused ? .isSelected : [])
        .accessibilityIdentifier("ipad.editor.focus")
    }

    private func touchDock(opened: Binding<Bool>) -> some View {
        HStack(spacing: 2) {
            dockTool(.film, title: L("Film"), icon: "film", opened: opened)
            dockTool(.adjust, title: L("Adjust"), icon: "slider.horizontal.3", opened: opened)
                .overlay(alignment: .top) { PadEditedDot(session: session).offset(x: 14, y: 7) }
            Button {
                original = false; comparing = false
                cropAction?()
            } label: {
                dockLabel(L("Crop"), "crop", selected: false)
            }
            .disabled(cropAction == nil)
            .accessibilityIdentifier("ipad.editor.crop")
            dockTool(.advanced, title: L("Advanced"), icon: "dial.medium", opened: opened)
        }
        .padding(4)
    }

    /// A second tap on the active tool folds its tray.
    private func dockTool(_ tool: PadEditorTool, title: String, icon: String, opened: Binding<Bool>) -> some View {
        let active = opened.wrappedValue && touchMode == tool
        return Button {
            if active {
                withAnimation(motion) { opened.wrappedValue = false }
                return
            }
            withAnimation(motion) { opened.wrappedValue = true }
            touchMode = tool
            original = false
            if tool == .advanced { touchAdvanced = nil }
            else {
                LayersStage.shared.arranging = nil
                session.pick(row: .film)
                session.show(tool == .adjust ? .edit : .develop)
                session.pageNavigation.tool = .adjust
                session.pageNavigation.step = .filmAndPaper
            }
        } label: {
            dockLabel(title, icon, selected: active)
        }
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityHint(active ? L("Hide") : "")
        .accessibilityIdentifier("ipad.editor." + tool.rawValue)
    }

    private func dockLabel(_ title: String, _ symbol: String, selected: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 18, weight: selected ? .semibold : .medium))
            Text(title).font(.subheadline.weight(selected ? .bold : .medium)).lineLimit(1)
        }
        .frame(minWidth: 48, maxWidth: .infinity, minHeight: 52)
        .foregroundStyle(selected ? Theme.onSelection : Theme.secondaryText)
        .background(selected ? Theme.selection : Color.clear, in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
    }

    private func selectAdvanced(_ section: PadAdvancedTool) {
        touchAdvanced = section
        if section != .layers {
            LayersStage.shared.arranging = nil
            session.pick(row: .film)
        }
        switch section {
        case .darkroom:
            session.show(.edit)
            session.pageNavigation.tool = .darkroom
            session.pageNavigation.closeDarkroom()
        case .adjustments:
            session.show(.edit)
            session.pageNavigation.tool = .adjust
        case .layers, .decode, .histogram, .format:
            session.show(.develop)
            session.pageNavigation.step = section == .format ? .format : .filmAndPaper
        }
    }

    private var advancedTools: some View {
        VStack(spacing: 0) {
            if let section = touchAdvanced {
                Button {
                    LayersStage.shared.arranging = nil
                    touchAdvanced = nil
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.backward").foregroundStyle(Theme.secondaryText)
                        Text(section.title).font(.headline)
                        Spacer()
                    }
                    .padding(.horizontal, 16).frame(minHeight: 46).contentShape(Rectangle())
                }
                .accessibilityLabel(L("Back") + " · " + L("Advanced"))
                .accessibilityIdentifier("ipad.editor.advanced.back")
                Divider()
                GeometryReader { geo in
                    switch section {
                    case .layers:
                        if let pick = LayersStage.shared.arranging(frame.id) {
                            ScrollView { ArrangeColumn(session: session, frame: frame, pick: pick) }
                        } else {
                            ScrollView {
                                VStack(spacing: 4) {
                                    LayersPanel(session: session, frame: frame)
                                        .frame(height: LayersPanel.height(session.layerPiece, session: session))
                                    if session.layerPick != .film {
                                        columnPanel(width: geo.size.width, room: max(180, geo.size.height))
                                            .frame(minHeight: 180)
                                    }
                                }
                            }
                        }
                    case .histogram:
                        ScrollView { histogramPanel.frame(height: HistogramPanel.height()) }
                    case .darkroom:
                        VStack(spacing: 0) {
                            if let page = navigation.darkroom { darkroomBar(page) }
                            ScrollView { panel.frame(maxWidth: .infinity) }
                        }
                    case .format:
                        ScrollView { panel.frame(maxWidth: .infinity) }
                    case .decode:
                        ScrollView { decodeSection }
                    case .adjustments:
                        AdjustColumn(session: session, state: $adjustState)
                    }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 4) {
                        ForEach(PadAdvancedTool.allCases, id: \.self) { tool in
                            Button { selectAdvanced(tool) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: tool.symbol).font(.title3)
                                        .foregroundStyle(Theme.accentFill).frame(width: 30)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(tool.title).font(.headline)
                                        Text(tool.detail).font(.caption).foregroundStyle(Theme.secondaryText)
                                    }
                                    Spacer(minLength: 3)
                                    Image(systemName: "chevron.forward").font(.caption2.weight(.bold))
                                        .foregroundStyle(Theme.secondaryText)
                                }
                                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 55)
                                .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("ipad.editor.advanced." + tool.rawValue)
                        }
                    }
                    .padding(8)
                }
            }
        }
    }
}

/// Keep the momentary original separate from the persistent split and original modes.
private struct PadThumbRail: View {
    let vertical: Bool
    let session: OpenFrameSession
    @Binding var comparing: Bool
    @Binding var original: Bool
    @Binding var holding: Bool
    let compareEnabled: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        layout {
            compareButton
            Divider().frame(width: vertical ? 30 : 1, height: vertical ? 1 : 30)
            Button { session.undo() } label: { glyph("arrow.uturn.backward") }
                .disabled(!session.canUndo)
                .accessibilityLabel(L("Undo")).accessibilityIdentifier("ipad.editor.undo")
            Button { session.redo() } label: { glyph("arrow.uturn.forward") }
                .disabled(!session.canRedo)
                .accessibilityLabel(L("Redo")).accessibilityIdentifier("ipad.editor.redo")
        }
        .padding(4)
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .padGlass(in: Capsule())
        .fixedSize()
        .onChange(of: scenePhase) { _, phase in if phase != .active { holding = false } }
        .onDisappear { holding = false }
    }

    private var compareButton: some View {
        let lit = comparing || original || holding
        let title = original ? L("Original", as: "the picture") : L("Compare")
        return ZStack {
            VStack(spacing: 3) {
                Image(systemName: "rectangle.lefthalf.inset.filled").font(.system(size: 20, weight: .medium))
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(lit ? Theme.onSelection : Theme.text)
            .accessibilityHidden(true)
            PadComparePress(title: title, selected: lit, enabled: compareEnabled && scenePhase == .active,
                            tap: toggle, held: { holding = $0 }, toggleOriginal: {
                comparing = false
                original.toggle()
            })
        }
        .frame(width: 60, height: vertical ? 56 : 48)
        .background(lit ? Theme.selection : Color.primary.opacity(0.08), in: Capsule())
    }

    private func toggle() {
        guard compareEnabled else { return }
        if original { original = false } else { comparing.toggle() }
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 18, weight: .medium))
            .frame(width: vertical ? 56 : 48, height: 48)
            .contentShape(Rectangle())
    }
}

/// A short release activates the button. A hold previews independently until release or cancellation.
private struct PadComparePress: UIViewRepresentable {
    let title: String
    let selected: Bool
    let enabled: Bool
    let tap: () -> Void
    let held: (Bool) -> Void
    let toggleOriginal: () -> Void

    func makeUIView(context: Context) -> Press { Press() }

    func updateUIView(_ press: Press, context: Context) {
        press.tap = tap
        press.held = held
        press.isEnabled = enabled
        if !enabled { press.finish() }
        press.isAccessibilityElement = true
        press.accessibilityTraits = selected ? [.button, .selected] : .button
        if !enabled { press.accessibilityTraits.insert(.notEnabled) }
        press.accessibilityLabel = title
        press.accessibilityHint = L("Hold to show the original")
        press.accessibilityIdentifier = "ipad.editor.compare"
        press.accessibilityCustomActions = [UIAccessibilityCustomAction(name: L("Original", as: "the picture")) { _ in
            guard enabled else { return false }
            toggleOriginal()
            return true
        }]
    }

    static func dismantleUIView(_ press: Press, coordinator: ()) { press.finish() }

    final class Press: UIControl {
        var tap: (() -> Void)?
        var held: ((Bool) -> Void)?
        private var deadline: Task<Void, Never>?
        private var heldDown = false
        private var cancelled = false

        override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            finish()
            cancelled = false
            deadline = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self, isEnabled, !cancelled, window != nil else { return }
                heldDown = true
                held?(true)
            }
            return true
        }

        override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            if !bounds.insetBy(dx: -12, dy: -12).contains(touch.location(in: self)) { finish() }
            return true
        }

        override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
            let activate = !cancelled && !heldDown && isEnabled
                && touch.map { bounds.insetBy(dx: -12, dy: -12).contains($0.location(in: self)) } == true
            finish()
            if activate { tap?() }
        }

        override func cancelTracking(with event: UIEvent?) { finish() }

        override func accessibilityActivate() -> Bool {
            guard isEnabled else { return false }
            tap?()
            return true
        }

        func finish() {
            deadline?.cancel()
            deadline = nil
            cancelled = true
            if heldDown { heldDown = false; held?(false) }
        }
    }
}

private struct PadEditedDot: View {
    let session: OpenFrameSession
    private static let controls: [Layer2Control] = [.brightness, .exposure, .contrast, .highlights, .shadows,
                                                    .saturation, .temperature, .tint]
    var body: some View {
        let edited = Self.controls.contains { abs(session.shownAdjustments[$0] - $0.rest) > 0.0001 }
        Circle().fill(Theme.accent).frame(width: 6, height: 6)
            .opacity(edited ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The side tray keeps its width while folded, so a stock or an exposure can be judged in place.
private struct PadEditorArrangement<Canvas: View, Panel: View, Tools: View>: View {
    let mode: PadEditorTool
    let advancedIndex: Bool
    let detailHeight: CGFloat?
    let focused: Bool
    @ViewBuilder let canvas: () -> Canvas
    @ViewBuilder let panel: (Bool) -> Panel
    @ViewBuilder let tools: (Binding<Bool>) -> Tools
    @AppStorage("ipad.editor.trayOpened") private var opened = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width >= 680 && geo.size.width > geo.size.height * 1.08
            let width = min(352, max(295, geo.size.width * 0.31))
            let panelWidth = side ? width : min(geo.size.width - 16, 820)
            let columns = max(1, Int((panelWidth - 16 + 10) / 240))
            let indexRows = (PadAdvancedTool.allCases.count + columns - 1) / columns
            let idealHeight = advancedIndex ? CGFloat(indexRows * 59 + 16) : detailHeight
            let maxTrayHeight = side ? max(80, geo.size.height - 138) : min(340, geo.size.height * 0.40)
            let limitedHeight = idealHeight.map { min($0, maxTrayHeight) }
            let layout = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                canvas().frame(maxWidth: .infinity, maxHeight: .infinity)
                if !focused {
                    VStack(spacing: 0) {
                        if side && (!opened || limitedHeight != nil) { Spacer(minLength: 0) }
                        VStack(spacing: 0) {
                            if opened {
                                if !side && mode == .film && geo.size.height < 630 {
                                    ScrollView { panel(false) }
                                        .frame(height: max(110, geo.size.height * 0.32))
                                } else {
                                    panel(side)
                                        .frame(height: limitedHeight ?? (!side && mode == .advanced ? maxTrayHeight : nil))
                                        .frame(maxHeight: side && limitedHeight == nil ? .infinity : nil, alignment: .top)
                                }
                                Divider().padding(.horizontal, 12)
                            }
                            tools($opened)
                        }
                        .padGlass(in: RoundedRectangle(cornerRadius: 24))
                    }
                    .frame(width: side ? width : nil)
                    .frame(maxWidth: side ? nil : (opened ? 820 : 348), maxHeight: side ? .infinity : nil)
                    .padding(.horizontal, 8).padding(.bottom, 8)
                }
            }
            .padding(.top, focused ? 0 : 64)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: opened)
        .onChange(of: mode) { _, _ in opened = true }
    }
}

@Observable
final class PadStockBrowser {
    var material = StockPreviewCard.Strip.film
    var filmPosition: String?
    var paperPosition: String?
}

/// Three recently auditioned film stocks per frame in this app session.
@MainActor @Observable
final class PadRecentStocks {
    static let shared = PadRecentStocks()
    private var tried: [UUID: [String]] = [:]

    func list(_ frame: UUID) -> [String] { tried[frame] ?? [] }

    func note(_ stock: String, on frame: UUID) {
        var list = tried[frame] ?? []
        guard list.first != stock else { return }
        list.removeAll { $0 == stock }
        list.insert(stock, at: 0)
        tried[frame] = Array(list.prefix(3))
    }
}

/// Each cell has its own visibility ticket. The same stock can occur in the grid and the recent row.
private struct PadStockVisibility: ViewModifier {
    let side: Bool
    let viewport: CGSize
    let changed: (UUID, Bool) -> Void
    @State private var ticket = UUID()

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 18, *) {
                content.onScrollVisibilityChange(threshold: 0.01) { changed(ticket, $0) }
            } else {
                content.onGeometryChange(for: Bool.self) { geo in
                    let card = geo.frame(in: .scrollView(axis: side ? .vertical : .horizontal))
                    return card.intersects(CGRect(origin: .zero, size: viewport))
                } action: { changed(ticket, $0) }
            }
        }
        .onDisappear { changed(ticket, false) }
    }
}

/// The film tray shares the engine action and its lifetime with this frame's editing session.
private struct PadPrintBalanceButton: View {
    let session: OpenFrameSession
    let showEdit: () -> Void

    private var working: Bool {
        if case .working = session.lightSolveState { return true }
        return false
    }

    private var hint: String {
        if let reason = session.lightSolveUnavailableReason { return reason }
        let params = session.edit.params
        let catalog = StockCatalog.shared
        if params.digitalIntermediate || catalog.isScanned(params) { return L("Measure film exposure.") }
        if catalog.isSilverPrint(params) { return L("Meter film exposure and restore the paper’s base contrast filters.") }
        return L("Auto-meter film exposure and apply neutral print filters.")
    }

    var body: some View {
        Button {
            showEdit()
            session.solveLight()
        } label: {
            VStack(spacing: 2) {
                if working {
                    ProgressView().controlSize(.small).frame(height: 22)
                } else {
                    Image(systemName: "scope").font(.title3.weight(.medium)).frame(height: 22)
                }
                Text(L("Auto Meter")).font(.caption.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 6)
            .frame(minWidth: 48, minHeight: 50)
            .foregroundStyle(Theme.text)
            .tint(Theme.text)
            .background(Theme.accentFill.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(working || !session.canSolveLight)
        .opacity(working || session.canSolveLight ? 1 : Theme.disabledOpacity)
        .accessibilityLabel(L("Auto Meter"))
        .accessibilityHint(hint)
        .accessibilityIdentifier("ipad.editor.solve")
    }
}

private struct PadPrintBalanceFeedback: View {
    let session: OpenFrameSession

    var body: some View {
        Group {
            switch session.lightSolveState {
            case .idle: EmptyView()
            case .working:
                row(title: L("Metering film exposure…"), detail: nil, icon: nil, working: true)
            case .superseded:
                row(title: L("Settings changed. Meter again."), detail: nil,
                    icon: "arrow.clockwise", retry: true)
            case let .solved(ev, filters, switchedFromCustom):
                let title = L("Metered film exposure") + " " + Fmt.signed(ev, decimals: 2) + " EV"
                let filterDetail = filters.map {
                    let title = StockCatalog.shared.isSilverPrint(session.edit.params)
                        ? L("Paper contrast filters") : L("Neutral print filters")
                    return title + "    " + pack(c: $0.c, m: $0.m, y: $0.y)
                }
                row(title: title, detail: filterDetail, icon: "checkmark.circle.fill",
                    note: switchedFromCustom ? L("Switched from custom to automatic metering.") : nil)
            case let .failed(message):
                row(title: L("Couldn’t meter this frame"), detail: message, icon: "exclamationmark.circle")
            }
        }
    }

    private func pack(c: Double, m: Double, y: Double) -> String {
        String(format: "C %.1f  M %.1f  Y %.1f", locale: Locale.current, c, m, y)
    }

    private func row(title: String, detail: String?, icon: String?, note: String? = nil,
                     working: Bool = false, retry: Bool = false) -> some View {
        let spoken = [title, detail, note].compactMap { $0 }.joined(separator: "\n")
        return HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon).foregroundStyle(Theme.text).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                if let detail {
                    Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(Theme.secondaryText)
                }
                if let note {
                    Text(note).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityIdentifier("ipad.editor.solve.status")
            if retry {
                Button { session.solveLight() } label: {
                    Text(L("Meter Again"))
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 8)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Theme.text.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!session.canSolveLight)
                .accessibilityIdentifier("ipad.editor.solve.retry")
            }
            Button { session.cancelLightSolve() } label: {
                Image(systemName: "xmark").font(.callout.weight(.medium))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(working ? L("Cancel") : L("Close"))
            .accessibilityIdentifier(working ? "ipad.editor.solve.cancel" : "ipad.editor.solve.dismiss")
        }
        .padding(.leading, 14).padding(.trailing, 5)
        .frame(minHeight: 46)
        .onChange(of: spoken, initial: true) { _, _ in
            if !working, UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: spoken)
            }
        }
    }
}

private struct PadStockTray: View {
    let session: OpenFrameSession
    let strip: StockStrip
    let frameID: UUID
    let browser: PadStockBrowser
    let side: Bool
    let showEdit: () -> Void
    private var material: StockPreviewCard.Strip { browser.material }
    @State private var visible: [UUID: String] = [:]
    @State private var viewportSize: CGSize = .zero
    @State private var client = UUID()
    @State private var active = false
    @State private var filmKind: StockShelf = .all
    @State private var paperKind: StockShelf = .all
    private var shelf: Binding<StockShelf> {
        material == .film ? StockShelfMemory.shared.binding(.film, kind: $filmKind)
                          : StockShelfMemory.shared.binding(.paper, kind: $paperKind)
    }
    private var allCards: [StockPreviewCard] { material == .film ? strip.filmCards : strip.paperCards }
    private var cards: [StockPreviewCard] { shelf.wrappedValue.cards(allCards) }
    private var film: String { session.edit.params.filmStock }
    private var paper: String { StockPreviewRules.chosenPaper(session.edit.params) }
    private var chosen: String { material == .film ? film : paper }
    /// The film cards just tried on this picture, when there is more than the one in use to go back to.
    private var recent: [StockPreviewCard] {
        guard material == .film else { return [] }
        let found = PadRecentStocks.shared.list(frameID).compactMap { id in strip.filmCards.first { $0.stock == id } }
        return found.count > 1 ? found : []
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                materialButton(.film, L("Film"), StockCatalog.shared.stock(film)?.name ?? film)
                materialButton(.paper, L("Paper"), StockCatalog.shared.stock(paper)?.name
                               ?? strip.paperCards.first(where: { $0.stock == paper })?.shownName ?? paper)
            }
            .padding(.horizontal, 8).padding(.top, 5)
            HStack(spacing: 4) {
                StockShelfPill(title: L("Filter"), shelves: material == .film ? StockShelf.film : StockShelf.paper,
                               shelf: shelf, all: allCards)
                    .accessibilityIdentifier("ipad.editor.stockShelf")
                Spacer(minLength: 0)
                if session.pair == nil {
                    let applied = session.edit.appliesFilm
                    Button {
                        session.change { $0.setAppliesFilm(!applied) }
                        showEdit()
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: applied ? "power.circle.fill" : "power.circle")
                                .font(.title3)
                            Text(L("Effect")).font(.caption.weight(.medium))
                        }
                        .frame(minWidth: 48, minHeight: 50).contentShape(Rectangle())
                    }
                    .accessibilityLabel(L("Apply Film Emulation"))
                    .accessibilityValue(applied ? L("On") : L("Off"))
                    .accessibilityAddTraits(applied ? .isSelected : [])
                    .accessibilityIdentifier("ipad.editor.emulation")
                }
                PadPrintBalanceButton(session: session, showEdit: showEdit)
            }
            .padding(.horizontal, 8)
            PadPrintBalanceFeedback(session: session)
            ScrollViewReader { reader in
                ScrollView(side ? .vertical : .horizontal) {
                    if side {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                            swatches
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, 14).padding(.vertical, 10)
                    } else {
                        LazyHStack(spacing: 10) {
                            if !recent.isEmpty {
                                recentCards
                                Divider().frame(height: 64)
                            }
                            swatches
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, 12).padding(.vertical, 7)
                    }
                }
                .scrollPosition(id: viewport, anchor: .topLeading)
                .scrollIndicators(side ? .automatic : .hidden)
                .frame(height: side ? nil : 112)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { viewportSize = $0 }
                .onAppear {
                    if viewport.wrappedValue == nil { reader.scrollTo(chosen, anchor: .center) }
                }
                .onChange(of: chosen) { _, id in
                    if !visible.values.contains(material.rawValue + ":" + id) {
                        reader.scrollTo(id, anchor: .center)
                    }
                }
            }
            .id(material.rawValue + (side ? ".grid" : ".strip"))
            if side && !recent.isEmpty {
                Divider().padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Recent")).font(.caption.weight(.medium)).foregroundStyle(Theme.secondaryText)
                    HStack(spacing: 8) { recentCards }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider().padding(.horizontal, 12)
            PadEditSlider(session: session, control: .exposure, id: "ipad.editor.film.exposure",
                          label: true, number: true, showEdit: showEdit)
        }
        .onChange(of: session.edit, initial: true) { _, edit in strip.edit = edit; refresh() }
        .onChange(of: visible) { _, _ in refresh() }
        .onChange(of: material) { _, _ in refresh() }
        .onChange(of: recent.map(\.slot)) { _, _ in refresh() }
        .onAppear { active = true; refresh() }
        .onDisappear {
            active = false
            StripClients.release(strip, by: client)
        }
    }

    private func materialButton(_ option: StockPreviewCard.Strip, _ title: String, _ detail: String) -> some View {
        Button { browser.material = option } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(title).font(.caption.weight(.medium))
                    if material == option { Image(systemName: "checkmark").font(.caption2.weight(.bold)) }
                }.foregroundStyle(Theme.secondaryText)
                Text(detail)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2).minimumScaleFactor(0.9)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(material == option ? Color.primary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(detail)
        .accessibilityAddTraits(material == option ? .isSelected : [])
        .accessibilityIdentifier("ipad.editor." + (option == .paper ? "paper" : "filmMaterial"))
    }

    private var viewport: Binding<String?> {
        let film = material == .film
        return Binding(get: { film ? browser.filmPosition : browser.paperPosition }, set: { position in
            guard let position else { return }
            if film { browser.filmPosition = position } else { browser.paperPosition = position }
        })
    }

    private func tapped(_ card: StockPreviewCard) {
        if card.strip == .film {
            let recent = PadRecentStocks.shared
            if recent.list(frameID).isEmpty { recent.note(film, on: frameID) }
            recent.note(card.stock, on: frameID)
        }
        showEdit()
    }

    private func visibility(_ slot: String) -> PadStockVisibility {
        PadStockVisibility(side: side, viewport: viewportSize) { ticket, isVisible in
            if isVisible { visible[ticket] = slot } else { visible[ticket] = nil }
        }
    }

    private func refresh() {
        guard active else { return }
        guard session.edit.appliesFilm else {
            StripClients.release(strip, by: client)
            return
        }
        let browseCards = cards
        let inScroll = Set(visible.values)
        let wanted = side ? inScroll.union(recent.map(\.slot)) : inScroll
        let shown = browseCards.filter { wanted.contains($0.slot) }
        // Render everything on screen first, then warm one neighbouring stock on each edge.
        let nearby = browseCards.indices.compactMap { index -> StockPreviewCard? in
            let card = browseCards[index]
            guard !wanted.contains(card.slot) else { return nil }
            let follows = index > 0 && inScroll.contains(browseCards[index - 1].slot)
            let precedes = index + 1 < browseCards.count && inScroll.contains(browseCards[index + 1].slot)
            return follows || precedes ? card : nil
        }
        StripClients.show(shown + nearby, on: strip, by: client)
    }

    private var swatches: some View {
        ForEach(cards) { card in
            let selected = session.edit.appliesFilm && card.stock == chosen
            StockCardButton(session: session, strip: strip, card: card, selected: selected,
                            live: session.edit.appliesFilm, activateFilmOnPick: true, tapped: { tapped(card) }) { state, starred in
                cardFace(card, state: state, starred: starred, selected: selected)
            }
            .id(card.stock)
            .modifier(visibility(card.slot))
        }
    }

    /// The stocks just tried, as small squares: one touch goes back to one.
    private var recentCards: some View {
        ForEach(recent) { card in
            let selected = session.edit.appliesFilm && card.stock == film
            StockCardButton(session: session, strip: strip, card: card, selected: selected,
                            live: session.edit.appliesFilm, activateFilmOnPick: true,
                            accessibilityID: "ipad.editor.recent." + card.stock, tapped: { tapped(card) }) { state, _ in
                VStack(alignment: .leading, spacing: 4) {
                    picture(card, state: state)
                        .frame(width: 58, height: 58)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay { ring(selected, radius: 9) }
                    Text(card.shownName).font(.caption2.weight(selected ? .bold : .medium))
                        .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
                        .lineLimit(1).frame(width: 58, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .id("recent:" + card.stock)
            .modifier(visibility(card.slot))
        }
    }

    private func picture(_ card: StockPreviewCard, state: StockPreviewState?) -> some View {
        Rectangle()
            .fill(StockCatalog.shared.stock(card.stock)?.color ?? Theme.card)
            .overlay {
                if let image = state?.image {
                    GeometryReader { geo in
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                    }
                } else if state?.isRendering == true {
                    ProgressView().controlSize(.small).tint(.white)
                }
            }
    }

    /// Leave space between the selection ring and the image.
    @ViewBuilder private func ring(_ selected: Bool, radius: CGFloat) -> some View {
        if selected {
            RoundedRectangle(cornerRadius: radius + 3).strokeBorder(Theme.selectionFrame, lineWidth: 2.5).padding(-4)
        }
    }

    private func cardFace(_ card: StockPreviewCard, state: StockPreviewState?, starred: Bool, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            picture(card, state: state)
                .aspectRatio(side ? 1.65 : 1.72, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay { ring(selected, radius: 9) }
                .overlay(alignment: .topTrailing) {
                    if !selected, starred { StockStar().padding(5) }
                }
            Text(card.shownName).font(.footnote.weight(selected ? .bold : .medium))
                .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
                .lineLimit(side ? 2 : 1)
        }
        .frame(width: side ? nil : 107, alignment: .topLeading)
        .frame(maxWidth: side ? .infinity : nil, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Both iPad exposure controls edit the same Layer 2 EV. Other adjustments retain their continuous range.
private struct PadEditSlider: View {
    let session: OpenFrameSession
    let control: Layer2Control
    let id: String
    let label: Bool
    let number: Bool
    let showEdit: () -> Void
    @State private var dragging = false

    private var value: Double { session.shownAdjustments[control] }
    private var displayValue: String { control.text(value) + (control == .exposure ? " EV" : "") }

    var body: some View {
        HStack(spacing: 2) {
            if label || number {
                VStack(alignment: .leading, spacing: 1) {
                    if label { Text(control.title).font(.caption.weight(.medium)).foregroundStyle(Theme.secondaryText) }
                    if number {
                        Text(displayValue).font(.subheadline.monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .frame(minWidth: label ? 58 : nil, alignment: .leading)
                .accessibilityHidden(true)
            }
            if control == .exposure {
                nudge(up: false)
                PadExposureTrack(value: binding, id: id, title: control.title, reading: displayValue, editing: editing)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .sensoryFeedback(.selection, trigger: value) { _, _ in dragging }
                nudge(up: true)
            } else {
                Slider(value: binding, in: control.range, onEditingChanged: editing)
                    .tint(Theme.text).frame(minHeight: 48)
                    .accessibilityLabel(control.title).accessibilityValue(displayValue)
                    .accessibilityIdentifier(id)
            }
            Button {
                showEdit()
                session.changeEdit { $0[control] = control.rest }
            } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 46, height: 46).contentShape(Circle())
            }
            .disabled(value == control.rest)
            .accessibilityLabel(L("Reset") + " " + control.title)
            .accessibilityIdentifier(id + ".reset")
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .onDisappear { if dragging { editing(false) } }
    }

    private func nudge(up: Bool) -> some View {
        Button {
            // Imported and desktop edits may lie between detents. Advance to the next one in this direction.
            let thirds = value * 3
            let next = up ? floor(thirds + 0.000001) + 1 : ceil(thirds - 0.000001) - 1
            binding.wrappedValue = next / 3
        } label: {
            Image(systemName: up ? "plus" : "minus").font(.body.weight(.medium))
                .frame(width: 44, height: 48).contentShape(Rectangle())
        }
        .disabled(up ? value >= control.range.upperBound : value <= control.range.lowerBound)
        .accessibilityLabel(control.title + (up ? " +⅓ EV" : " −⅓ EV"))
        .accessibilityIdentifier(id + (up ? ".increase" : ".decrease"))
    }

    private var binding: Binding<Double> {
        Binding(get: { value }, set: { next in
            // Store a canonical zero, including when a native slider crosses it from below.
            let rounded = control == .exposure ? (next * 3).rounded() / 3 : next
            guard rounded != value else { return }
            showEdit()
            session.moveEdit { $0[control] = rounded == 0 ? 0 : rounded }
        })
    }

    private func editing(_ active: Bool) {
        guard dragging != active else { return }
        dragging = active
        if active {
            showEdit()
            session.beganEdit()
        } else {
            session.endedEdit()
        }
    }
}

/// A short exposure track must respond to a one-detent touch even when it travels less than the system's
/// drag threshold. Keep the system slider face and accessibility semantics with a 48-point touch area.
private struct PadExposureTrack: UIViewRepresentable {
    @Binding var value: Double
    let id: String
    let title: String
    let reading: String
    let editing: (Bool) -> Void

    func makeUIView(context: Context) -> Track {
        let slider = Track()
        let range = Layer2Control.exposure.range
        slider.minimumValue = Float(range.lowerBound)
        slider.maximumValue = Float(range.upperBound)
        slider.tintColor = .label
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        slider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return slider
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Track, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 100, height: 48)
    }

    func updateUIView(_ slider: Track, context: Context) {
        slider.value = Float(value)
        slider.accessibilityIdentifier = id
        slider.accessibilityLabel = title
        slider.accessibilityValue = reading
        slider.editing = editing
        slider.moved = { value = $0 }
    }

    final class Track: UISlider {
        override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 48) }
        override var accessibilityFrame: CGRect {
            get { UIAccessibility.convertToScreenCoordinates(bounds, in: self) }
            set { super.accessibilityFrame = newValue }
        }
        var editing: ((Bool) -> Void)?
        var moved: ((Double) -> Void)?

        override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            editing?(true)
            update(at: touch)
            return true
        }

        override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            update(at: touch)
            return true
        }

        override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
            if let touch { update(at: touch) }
            editing?(false)
        }

        override func cancelTracking(with event: UIEvent?) { editing?(false) }

        override func accessibilityIncrement() { apply(floor(Double(value) * 3 + 0.000001) / 3 + 1.0 / 3.0) }
        override func accessibilityDecrement() { apply(ceil(Double(value) * 3 - 0.000001) / 3 - 1.0 / 3.0) }

        private func update(at touch: UITouch) {
            let track = trackRect(forBounds: bounds)
            let first = thumbRect(forBounds: bounds, trackRect: track, value: minimumValue).midX
            let last = thumbRect(forBounds: bounds, trackRect: track, value: maximumValue).midX
            guard abs(last - first) > 1 else { return }
            let fraction = Double((touch.location(in: self).x - first) / (last - first))
            apply(Double(minimumValue) + fraction * Double(maximumValue - minimumValue))
        }

        private func apply(_ proposed: Double) {
            let value = min(max((proposed * 3).rounded() / 3, Double(minimumValue)), Double(maximumValue))
            guard Float(value) != self.value else { return }
            self.value = Float(value)
            moved?(value)
        }
    }
}

private struct PadAdjustmentTray: View {
    let session: OpenFrameSession
    @Binding var control: Layer2Control
    let side: Bool
    let showEdit: () -> Void
    private let controls: [Layer2Control] = [.brightness, .exposure, .contrast, .highlights, .shadows, .saturation, .temperature, .tint]
    private var value: Double { session.shownAdjustments[control] }

    var body: some View {
        VStack(spacing: 0) {
            if side {
                HStack {
                    Text(control.title).font(.title3.weight(.semibold))
                    Spacer()
                    Text(control.text(value)).font(.title3.monospacedDigit())
                }.padding(.horizontal, 18).padding(.top, 16)
                slider
                Divider().padding(.horizontal, 12)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(controls) { item in choice(item) }
                    }.padding(8)
                }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) { ForEach(controls) { item in choice(item) } }
                        .padding(.horizontal, 8).padding(.top, 5)
                }
                .scrollIndicators(.hidden)
                slider
            }
        }
    }

    private func choice(_ item: Layer2Control) -> some View {
        Button { control = item } label: {
            HStack(spacing: 8) {
                if side { Image(systemName: symbol(item)).frame(width: 24) }
                Text(item.title).font(.subheadline.weight(item == control ? .semibold : .regular))
                if side {
                    Spacer()
                    let shown = session.shownAdjustments[item]
                    Text(item.text(shown))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(abs(shown - item.rest) > 0.0001 ? Theme.accent : Theme.secondaryText)
                }
            }
            .padding(.horizontal, 12).frame(minHeight: 46)
            .background(item == control ? Color.primary.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("ipad.editor.adjust." + item.rawValue)
        .accessibilityAddTraits(control == item ? .isSelected : [])
    }

    private func symbol(_ item: Layer2Control) -> String {
        switch item {
        case .brightness: "sun.max"
        case .exposure: "plusminus.circle"
        case .contrast: "circle.lefthalf.filled"
        case .highlights: "sun.max.fill"
        case .shadows: "circle.bottomhalf.filled"
        case .saturation: "drop.fill"
        case .temperature: "thermometer.medium"
        default: "eyedropper"
        }
    }

    private var slider: some View {
        PadEditSlider(session: session, control: control, id: "ipad.editor.slider." + control.rawValue,
                      label: false, number: !side, showEdit: showEdit)
            .id(control)
    }
}
#endif
