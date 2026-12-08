#if !targetEnvironment(macCatalyst)
import SwiftUI

enum PadEditorTool: String {
    case film, format, adjust, layers
}

enum PadFilmSubtab: String, CaseIterable, Identifiable {
    case stocks, develop
    var id: String { rawValue }
    var title: String {
        switch self {
        case .stocks: L("Film & Paper")
        case .develop: L("Decode")
        }
    }
}

extension DevelopWorkspace {
    var touchEditor: some View {
        let aspect = CGFloat(DevelopedFrameView.shownAspect(frame: frame, edit: session.edit, model: model,
                                                           developed: session.developed))
        return PadEditorArrangement(mode: touchMode, filmTab: touchFilmTab, focused: touchFocused) {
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
                        .overlay(alignment: .topTrailing) {
                            if !touchFocused && touchHistogramShown {
                                PadFloatingHistogram(session: session, exposure: frame.exposure) {
                                    withAnimation(motion) { touchHistogramShown = false }
                                }
                                .padding(.leading, hasGutter ? 76 : 12)
                                .padding(.trailing, 12)
                                .padding(.top, 12)
                                .padding(.bottom, bottomRail ? 12 : 62)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
                            }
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
                PadFilmWorkspace(session: session, frame: frame, strip: stockStrip, tab: $touchFilmTab,
                                 browser: touchStockBrowser, side: side, decode: decodeSection {
                                     touchMode = .layers
                                 },
                                 showEdit: { original = false })
            case .format:
                padFormatPanel
            case .adjust:
                PadAdjustPanel(session: session, state: $adjustState, side: side, showEdit: { original = false })
            case .layers:
                padLayersPanel
            }
        } tools: { opened in
            touchDock(opened: opened)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .preference(key: PadEditorFocusPreference.self, value: touchFocused)
        .task(id: frame.id) {
            let store = MacLibraryUI.store(model)
            if store.hasMore, store.images.last?.develop?.frameID == frame.id {
                await store.loadMore()
            }
        }
        .onChange(of: session.edit) { _, _ in
            if original { original = false }
        }
        .onChange(of: frame.id) { _, _ in
            touchFocused = false
            touchRailHeld = false
            touchStockBrowser = PadStockBrowser()
            MaskTools.shared.putDown()
            if !frame.edit.appliesFilm && touchMode == .format {
                touchMode = .film
                touchFilmTab = .stocks
            }
        }
        .onDisappear {
            touchRailHeld = false
            MaskTools.shared.putDown()
        }
        .onChange(of: LayersStage.shared.arranging(frame.id)) { _, pick in
            if pick != nil { touchMode = .layers; touchFocused = false }
        }
        .layerSheets(session: session, frame: frame)
    }

    private var padFormatMoved: Bool {
        guard session.edit.appliesFilm else { return false }
        return Self.wideFormatScopes.contains { changesAnything($0) }
            || session.edit.filmEdge.active
            || session.edit.dateBack.active
    }

    private var padFormatPanel: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("Frame"))
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                if pair == nil && session.edit.appliesFilm {
                    let canReset = Self.wideFormatScopes.contains { changesAnything($0) }
                    Button {
                        original = false
                        resetScopes(Self.wideFormatScopes)
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .frame(width: 40, height: 40)
                            .background(Theme.card.opacity(0.75), in: Circle())
                            .contentShape(Circle())
                    }
                    .disabled(!canReset)
                    .opacity(canReset ? 1 : Theme.disabledOpacity)
                    .accessibilityLabel(L("Reset") + " " + L("Frame"))
                    .accessibilityIdentifier("ipad.editor.format.reset")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
            Divider().padding(.horizontal, 12)
            if session.edit.appliesFilm {
                ScrollView(.vertical) {
                    panel.frame(maxWidth: .infinity, alignment: .top)
                }
                .scrollIndicators(.automatic)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Label(L("No Film"), systemImage: "film")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    Text(L("Choose a film stock to adjust frame format, grain, halation, and film edge."))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        touchMode = .film
                        touchFilmTab = .stocks
                    } label: {
                        Text(L("Film & Paper"))
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 40)
                            .padding(.horizontal, 14)
                    }
                    .padSettingsPrimary()
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(14)
                Spacer(minLength: 0)
            }
        }
    }

    private var padLayersPanel: some View {
        GeometryReader { geo in
            if let pick = LayersStage.shared.arranging(frame.id) {
                ScrollView(.vertical) {
                    VStack(spacing: 10) {
                        LayersPanel(session: session, frame: frame)
                            .fixedSize(horizontal: false, vertical: true)
                        ArrangeColumn(session: session, frame: frame, pick: pick)
                    }
                    .padding(.vertical, 6)
                }
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 10) {
                        LayersPanel(session: session, frame: frame)
                            .fixedSize(horizontal: false, vertical: true)
                        if session.layerPick != .film {
                            columnPanel(width: geo.size.width, room: max(220, geo.size.height))
                                .frame(minHeight: 220)
                        } else if (session.maskLayers?.items.isEmpty ?? true) && session.edit.watermarks.isEmpty && session.layerPiece.isSingle {
                            VStack(alignment: .leading, spacing: 6) {
                                Label(L("Local Masks & Watermarks"), systemImage: "sparkles.rectangle.stack")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.text)
                                Text(L("Tap Subject, Background, Brush, or + above to add a local adjustment mask or a watermark."))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.card.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .padding(.horizontal, 12)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.automatic)
            }
        }
    }

    private func rail(vertical: Bool) -> some View {
        PadThumbRail(vertical: vertical, session: session, comparing: $comparing, original: $original,
                     holding: $touchRailHeld, compareEnabled: hasOriginal)
    }

    private var touchFocusButton: some View {
        Button {
            if !touchFocused { MaskTools.shared.putDown() }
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

    private var hasExtraLayers: Bool {
        !session.layerPiece.isSingle
            || !(session.maskLayers?.items.isEmpty ?? true)
            || !session.edit.watermarks.isEmpty
    }

    private func touchDock(opened: Binding<Bool>) -> some View {
        HStack(spacing: 2) {
            dockTool(.film, title: L("Film"), icon: "film", opened: opened)
            dockTool(.format, title: L("Frame"), icon: "film.stack", opened: opened)
                .overlay(alignment: .top) {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                        .opacity(padFormatMoved ? 1 : 0)
                        .offset(x: 14, y: 7)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            dockTool(.adjust, title: L("Edit"), icon: "slider.horizontal.3", opened: opened)
                .overlay(alignment: .top) { PadEditedDot(session: session).offset(x: 14, y: 7) }
            dockTool(.layers, title: L("Layers"), icon: "square.3.layers.3d", opened: opened)
                .overlay(alignment: .top) {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                        .opacity(hasExtraLayers ? 1 : 0)
                        .offset(x: 14, y: 7)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            Button {
                MaskTools.shared.putDown()
                original = false; comparing = false
                cropAction?()
            } label: {
                dockLabel(L("Crop"), "crop", selected: false)
            }
            .disabled(cropAction == nil)
            .opacity(cropAction == nil ? Theme.disabledOpacity : 1)
            .accessibilityIdentifier("ipad.editor.crop")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
    }

    /// A second tap on the active tool folds its tray.
    private func dockTool(_ tool: PadEditorTool, title: String, icon: String, opened: Binding<Bool>) -> some View {
        let active = opened.wrappedValue && touchMode == tool
        return Button {
            if active {
                MaskTools.shared.putDown()
                withAnimation(motion) { opened.wrappedValue = false }
                return
            }
            withAnimation(motion) { opened.wrappedValue = true }
            touchMode = tool
            original = false
            if tool != .layers {
                MaskTools.shared.putDown()
                LayersStage.shared.arranging = nil
                if pair == nil { session.pick(row: .film) }
            }
            switch tool {
            case .film:
                session.show(.develop)
                session.pageNavigation.step = .filmAndPaper
            case .format:
                session.show(.develop)
                session.pageNavigation.step = .format
            case .adjust:
                session.show(.edit)
                session.pageNavigation.tool = .adjust
            case .layers:
                session.show(.develop)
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
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .frame(width: 48, height: 28)
                .foregroundStyle(selected ? Theme.onSelection : Theme.secondaryText)
                .background(selected ? Theme.selection : Color.clear, in: Capsule())
            Text(title).font(.footnote.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 50)
        .contentShape(Rectangle())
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
                .opacity(session.canUndo ? 1 : Theme.disabledOpacity)
                .accessibilityLabel(L("Undo")).accessibilityIdentifier("ipad.editor.undo")
            Button { session.redo() } label: { glyph("arrow.uturn.forward") }
                .disabled(!session.canRedo)
                .opacity(session.canRedo ? 1 : Theme.disabledOpacity)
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
    var body: some View {
        let edited = AdjustTool.allCases.contains { !session.adjustIsAtRest($0) }
        Circle().fill(Theme.accent).frame(width: 6, height: 6)
            .opacity(edited ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The side tray keeps its width while folded, so a stock or an exposure can be judged in place.
private struct PadEditorArrangement<Canvas: View, Panel: View, Tools: View>: View {
    let mode: PadEditorTool
    let filmTab: PadFilmSubtab
    let focused: Bool
    @ViewBuilder let canvas: () -> Canvas
    @ViewBuilder let panel: (Bool) -> Panel
    @ViewBuilder let tools: (Binding<Bool>) -> Tools
    @State private var opened = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width >= 680 && geo.size.width > geo.size.height * 1.08
            let width = min(372, max(316, geo.size.width * 0.33))
            let layout = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                canvas().frame(maxWidth: .infinity, maxHeight: .infinity)
                if !focused {
                    VStack(spacing: 0) {
                        if side && !opened { Spacer(minLength: 0) }
                        VStack(spacing: 0) {
                            if opened {
                                let portraitHeight: CGFloat? = if side {
                                    nil
                                } else if mode == .film && filmTab == .stocks {
                                    geo.size.height < 630 ? max(140, geo.size.height * 0.34) : nil
                                } else {
                                    min(360, geo.size.height * 0.42)
                                }
                                panel(side)
                                    .frame(height: portraitHeight)
                                    .frame(maxHeight: side ? .infinity : nil, alignment: .top)
                                Divider().padding(.horizontal, 12)
                            }
                            tools($opened)
                        }
                        .padGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .frame(width: side ? width : nil)
                    .frame(maxWidth: side ? nil : (opened ? 820 : 380), maxHeight: side ? .infinity : nil)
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
    var filmKind = StockShelf.all
    var paperKind = StockShelf.all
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

/// The Film tab's workspace: `Stocks` (swatches + category shelf + true Film Exposure) and `Decode` (WB, Scene Curve, Enlarger, HDR).
private struct PadFilmWorkspace: View {
    let session: OpenFrameSession
    let frame: LibraryFrame
    let strip: StockStrip?
    @Binding var tab: PadFilmSubtab
    let browser: PadStockBrowser
    let side: Bool
    let decode: DecodeSection
    let showEdit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(PadFilmSubtab.allCases) { option in
                        let active = tab == option
                        Button { tab = option } label: {
                            Text(option.title)
                                .font(.subheadline.weight(active ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .foregroundStyle(active ? Theme.onSelection : Theme.secondaryText)
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(active ? Theme.selection : Color.clear, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .accessibilityIdentifier("ipad.editor.film.tab." + option.rawValue)
                    }
                }
                .padding(3)
                .background(Theme.card.opacity(0.75), in: Capsule())

                if session.edit.appliesFilm { PadPrintBalanceButton(session: session, showEdit: showEdit) }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            if session.edit.appliesFilm { PadPrintBalanceFeedback(session: session) }

            switch tab {
            case .stocks:
                if let strip {
                    PadStockTray(session: session, strip: strip, frame: frame, browser: browser,
                                 side: side, showEdit: showEdit)
                        .id(frame.id.uuidString + (side ? ".grid" : ".strip"))
                } else {
                    ScrollView { FilmPanel(session: session, pro: false, includesPaper: true) }
                        .frame(maxHeight: 220)
                }
            case .develop:
                Divider().padding(.horizontal, 12)
                ScrollView(.vertical) {
                    decode.padding(.bottom, 8)
                }
                .scrollIndicators(.automatic)
            }
        }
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
            HStack(spacing: 5) {
                if working {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "scope").font(.subheadline.weight(.semibold))
                }
                Text(L("Auto Meter"))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 38)
            .foregroundStyle(Theme.text)
            .tint(Theme.text)
            .background(Theme.accentFill.opacity(0.24), in: Capsule())
            .contentShape(Capsule())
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
    let frame: LibraryFrame
    @Bindable var browser: PadStockBrowser
    let side: Bool
    let showEdit: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppServices.self) private var model

    private static let noFilmID = "ipad.editor.noFilm"
    private var material: StockPreviewCard.Strip { session.edit.appliesFilm ? browser.material : .film }
    private var memory: StockShelfMemory { .shared }
    private var filmShelf: StockShelf { memory.shelf(.film, otherwise: browser.filmKind) }
    private var paperShelf: StockShelf { memory.shelf(.paper, otherwise: browser.paperKind) }
    private var allPaperCards: [StockPreviewCard] {
        StockPreviewRules.paperShelf(under: session.edit.params.filmStock)
    }
    private var filteredFilmCards: [StockPreviewCard] { filmShelf.cards(strip.filmCards) }
    private var filteredPaperCards: [StockPreviewCard] { paperShelf.cards(allPaperCards) }

    @State private var visible: [UUID: String] = [:]
    @State private var viewportSize: CGSize = .zero
    @State private var client = UUID()
    @State private var active = false

    private var cards: [StockPreviewCard] { material == .film ? filteredFilmCards : filteredPaperCards }
    private var film: String { session.edit.params.filmStock }
    private var paper: String { StockPreviewRules.chosenPaper(session.edit.params) }
    private var chosen: String {
        guard session.edit.appliesFilm else { return Self.noFilmID }
        return material == .film ? film : paper
    }

    private var recent: [StockPreviewCard] {
        guard material == .film else { return [] }
        let found = PadRecentStocks.shared.list(frame.id).compactMap { id in strip.filmCards.first { $0.stock == id } }
        return found.count > 1 ? found : []
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                materialButton(.film, L("Film"), id: film, fallback: film)
                materialButton(.paper, L("Paper"), id: paper,
                               fallback: strip.paperCards.first(where: { $0.stock == paper })?.shownName ?? (paper.isEmpty ? L("No Paper") : paper))
                    .disabled(!session.edit.appliesFilm)
                    .opacity(session.edit.appliesFilm ? 1 : Theme.disabledOpacity)
                shelfMenu
            }
            .padding(.horizontal, 12)
            .padding(.top, 2)

            Divider().padding(.horizontal, 12)

            ScrollViewReader { reader in
                ScrollView(side ? .vertical : .horizontal) {
                    if side {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                            noFilmCard
                            swatches
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    } else {
                        LazyHStack(spacing: 10) {
                            noFilmCard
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
                .accessibilityIdentifier("ipad.editor.stockList")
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
            .id(material.rawValue + ":" + (material == .film ? filmShelf.rawValue : paperShelf.rawValue) + (side ? ".grid" : ".strip"))

            if side && !recent.isEmpty {
                Divider().padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Recent")).font(.caption.weight(.medium)).foregroundStyle(Theme.secondaryText)
                    HStack(spacing: 8) { recentCards }
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider().padding(.horizontal, 12)
            if FeatureFlags.halfFramePair, let pair = session.pair {
                exposureTargetPicker(pair)
            }
            if session.edit.appliesFilm { filmExposureRow }
        }
        .onChange(of: session.edit, initial: true) { _, edit in
            var preview = edit
            preview.setAppliesFilm(true)
            strip.edit = preview
            refresh()
        }
        .onChange(of: visible) { _, _ in refresh() }
        .onChange(of: material) { _, _ in refresh() }
        .onChange(of: filmShelf) { _, _ in refresh() }
        .onChange(of: paperShelf) { _, _ in refresh() }
        .onChange(of: StockPersonal.shared.revision) { _, _ in refresh() }
        .onChange(of: recent.map(\.slot)) { _, _ in refresh() }
        .onAppear { active = true; refresh() }
        .onDisappear {
            active = false
            StripClients.release(strip, by: client)
        }
    }

    private var shelfMenu: some View {
        let isFilm = material == .film
        let shelves = isFilm ? StockShelf.film : StockShelf.paper
        let current = isFilm ? filmShelf : paperShelf
        let all = isFilm ? strip.filmCards : allPaperCards
        let binding = isFilm
            ? memory.binding(.film, kind: $browser.filmKind)
            : memory.binding(.paper, kind: $browser.paperKind)
        return Menu {
            ForEach(shelves) { s in
                Button { binding.wrappedValue = s } label: {
                    if s == current { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                }
                .disabled(!s.holdsStock(in: all))
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: current == .favourites ? "star.fill" : "line.3.horizontal.decrease")
                    .font(.caption.weight(.semibold))
                if current != .all {
                    Text(current.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(current == .all ? Theme.secondaryText : Theme.onSelection)
            .padding(.horizontal, current == .all ? 10 : 11)
            .frame(minWidth: 38, minHeight: 44)
            .background(current == .all ? Theme.card.opacity(0.75) : Theme.selection, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(L("Filters"))
        .accessibilityValue(current.title)
        .accessibilityIdentifier("ipad.editor.stockShelf")
    }

    private func exposureTargetPicker(_ pair: HalfFramePair) -> some View {
        let targets = HalfFramePair.Layer.allCases.filter { $0 == .film || pair.pickedSide($0) != nil }
        return SegmentedSwitch(options: targets,
                               selection: Binding(get: { targets.contains(session.layer) ? session.layer : .film },
                                                  set: { session.pick($0) }),
                               title: { $0 == .film ? L("both frames") : pair.title($0) },
                               height: 44, track: Theme.card)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Film Exposure"))
        .accessibilityIdentifier("ipad.editor.film.exposure.target")
    }

    private var filmExposureBinding: Binding<Double> {
        let pair = FeatureFlags.halfFramePair ? session.pair : nil
        if let side = pair?.pickedSide(session.layer), pair != nil {
            let id = session.frameID
            return Binding(
                get: { session.pair?[side]?.exposureEV ?? 0 },
                set: { ev in
                    showEdit()
                    model.changePair(id) { piece, look in piece.exposure(ev, of: side, look: &look.params) }
                }
            )
        }
        return Binding(
            get: { session.edit.params.exposureCompensationEV },
            set: { ev in
                showEdit()
                session.binding(\.params.exposureCompensationEV).wrappedValue = ev
            }
        )
    }

    private var filmExposureRow: some View {
        let pair = FeatureFlags.halfFramePair ? session.pair : nil
        let holeSide = pair?.pickedSide(session.layer)
        let range: ClosedRange<Double> = holeSide == nil ? -8...8 : HalfFramePair.exposureRange
        let currentEV = filmExposureBinding.wrappedValue
        let atRest = abs(currentEV) < 0.0001
        let exposureTarget = pair.map { piece in
            holeSide.map { piece.title(.init($0)) } ?? L("both frames")
        }
        let exposureLabel = [L("Film Exposure"), exposureTarget].compactMap { $0 }.joined(separator: Fmt.dot)
        return HStack(spacing: 6) {
            ValueSlider(
                title: L("Film Exposure"),
                value: filmExposureBinding,
                range: range,
                rest: 0,
                step: 0.1,
                text: { Fmt.signed($0) + " EV" },
                detentAtRest: true,
                labelWidth: 74,
                fieldWidth: 72,
                onEditingChanged: { active in
                    if active { showEdit() }
                    session.editing(.shoot)(active)
                }
            )
            .accessibilityLabel(exposureLabel)
            .accessibilityIdentifier("ipad.editor.film.exposure")
            Button {
                showEdit()
                session.editing(.shoot)(true)
                filmExposureBinding.wrappedValue = 0
                session.editing(.shoot)(false)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 34, height: 38)
                    .contentShape(Circle())
            }
            .disabled(atRest)
            .opacity(atRest ? Theme.disabledOpacity : 1)
            .accessibilityLabel(L("Reset") + " " + exposureLabel)
            .accessibilityIdentifier("ipad.editor.film.exposure.reset")
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
        .rowEnabled(session.edit.appliesFilm)
    }

    private func materialButton(_ option: StockPreviewCard.Strip, _ title: String, id: String, fallback: String) -> some View {
        let stock = session.edit.appliesFilm ? StockCatalog.shared.stock(id) : nil
        let heading = stock.map { title + Fmt.dot + $0.brand } ?? title
        let detail = session.edit.appliesFilm ? (stock?.shortName ?? fallback) : (option == .film ? L("No Film") : "—")
        let selected = material == option
        return Button { browser.material = option } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(heading)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(selected ? Theme.text.opacity(0.78) : Theme.secondaryText)
                ViewThatFits(in: .horizontal) {
                    Text(detail).fixedSize()
                    if typeSize <= .large {
                        Text(detail).font(.footnote.weight(.semibold)).fixedSize()
                    }
                    Text(detail).fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 7).padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(selected ? Theme.card : Theme.card.opacity(0.42), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.selectionFrame.opacity(0.55), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(heading)
        .accessibilityValue(detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            browser.material = .film
            let recent = PadRecentStocks.shared
            if session.edit.appliesFilm && recent.list(frame.id).isEmpty { recent.note(film, on: frame.id) }
            recent.note(card.stock, on: frame.id)
        }
        showEdit()
    }

    private func visibility(_ slot: String) -> PadStockVisibility {
        PadStockVisibility(side: side, viewport: viewportSize) { ticket, isVisible in
            if isVisible { visible[ticket] = slot } else { visible[ticket] = nil }
        }
    }

    private func serves(_ card: StockPreviewCard) -> Bool {
        card.strip == .film || (strip.isLive(card) && StockPreviewRules.paperServes(card.stock, filmShelf: filmShelf))
    }

    private func refresh() {
        guard active else { return }
        let browseCards = cards.filter { serves($0) }
        let inScroll = Set(visible.values)
        let wanted = side ? inScroll.union(recent.map(\.slot)) : inScroll
        let shown = browseCards.filter { wanted.contains($0.slot) }
        let nearby = browseCards.indices.compactMap { index -> StockPreviewCard? in
            let card = browseCards[index]
            guard !wanted.contains(card.slot) else { return nil }
            let follows = index > 0 && inScroll.contains(browseCards[index - 1].slot)
            let precedes = index + 1 < browseCards.count && inScroll.contains(browseCards[index + 1].slot)
            return follows || precedes ? card : nil
        }
        StripClients.show(shown + nearby, on: strip, by: client)
    }

    @ViewBuilder private var noFilmCard: some View {
        if material == .film && !frame.isComposite {
            let selected = !session.edit.appliesFilm
            Button {
                guard !selected else { return }
                browser.material = .film
                showEdit()
                session.change { $0.setAppliesFilm(false) }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.card)
                        .aspectRatio(side ? 1.65 : 1.72, contentMode: .fit)
                        .overlay { Image(systemName: "circle.slash").font(.title2).foregroundStyle(Theme.secondaryText) }
                        .overlay { ring(selected, radius: 10) }
                    Text(L("No Film"))
                        .font(.footnote.weight(selected ? .bold : .medium))
                        .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
                }
                .frame(width: side ? nil : 107, alignment: .leading)
                .frame(maxWidth: side ? .infinity : nil, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(Self.noFilmID)
            .id(Self.noFilmID)
        }
    }

    private var swatches: some View {
        ForEach(cards) { card in
            let live = serves(card)
            let selected = session.edit.appliesFilm && card.stock == chosen
            StockCardButton(session: session, strip: strip, card: card, selected: selected,
                            live: live, activateFilmOnPick: true, tapped: { tapped(card) }) { state, starred in
                cardFace(card, state: state, starred: starred, selected: selected, live: live)
            }
            .disabled(!serves(card))
            .id(card.stock)
            .modifier(visibility(card.slot))
        }
    }

    private var recentCards: some View {
        ForEach(recent) { card in
            let selected = session.edit.appliesFilm && card.stock == film
            StockCardButton(session: session, strip: strip, card: card, selected: selected,
                            live: true, activateFilmOnPick: true,
                            accessibilityID: "ipad.editor.recent." + card.stock, tapped: { tapped(card) }) { state, _ in
                VStack(alignment: .leading, spacing: 4) {
                    picture(card, state: state)
                        .frame(width: 58, height: 58)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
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

    @ViewBuilder private func ring(_ selected: Bool, radius: CGFloat) -> some View {
        if selected {
            RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                .strokeBorder(Theme.selectionFrame, lineWidth: 2.5).padding(-4)
        }
    }

    private func cardFace(_ card: StockPreviewCard, state: StockPreviewState?, starred: Bool, selected: Bool, live: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            picture(card, state: state)
                .aspectRatio(side ? 1.65 : 1.72, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay { ring(selected, radius: 10) }
                .overlay(alignment: .topTrailing) {
                    if starred { StockStar().padding(6) }
                }
                .saturation(live ? 1 : 0)
                .opacity(live ? 1 : Theme.disabledOpacity)
            HStack(spacing: 4) {
                if card.strip == .paper, StockCatalog.shared.isRecommendedPairing(film: card.film, paper: card.stock),
                   let dot = StockCatalog.shared.stock(card.film)?.color {
                    Circle().fill(dot).frame(width: 6, height: 6)
                }
                Text(card.shownName)
                    .font(.footnote.weight(selected ? .bold : .medium))
                    .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
                    .lineLimit(side ? 2 : 1)
            }
            .opacity(live ? 1 : Theme.disabledOpacity)
        }
        .frame(width: side ? nil : 107, alignment: .topLeading)
        .frame(maxWidth: side ? .infinity : nil, alignment: .leading)
        .contentShape(Rectangle())
    }
}
#endif
