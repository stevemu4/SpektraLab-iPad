#if !targetEnvironment(macCatalyst)
import SwiftUI

/// The iPad editor's rail, Still's three (2026-12): 暗房 Layer 1 in the order it is done (`DarkroomRail`), 后期
/// Layer 2 (`FinishRail`), 图层 the masks, watermarks and a composite's pictures. Build 18's five trays — Film with
/// its two sub-tabs, Frame, Edit, Layers, and Crop opening a page — each drove the Mac's page navigation to show one
/// of its panels; the darkroom's controls were spread over three of them. The rail is 1.x's single darkroom again.
enum PadEditorTool: String, CaseIterable, Identifiable {
    case darkroom, finish, layers
    var id: String { rawValue }
    var title: String {
        switch self {
        case .darkroom: L("Darkroom")
        case .finish: L("Finish")
        case .layers: L("Layers")
        }
    }
}

extension DevelopWorkspace {
    var touchEditor: some View {
        let aspect = CGFloat(DevelopedFrameView.shownAspect(frame: frame, edit: session.edit, model: model,
                                                           developed: session.developed))
        // A crop of this frame is made here (`InlineCrop`): the editor stays under it, unseen and untouched, and the
        // crop draws its picture where the canvas was and its controls where the rail was (`CropScreen`).
        let cropping = inlineCrop
        return ZStack {
        PadEditorArrangement(mode: touchMode, focused: touchFocused) {
            GeometryReader { geo in
                let stripHeight = StockPreviewPanel.filmOnlyHeight(compact: true)
                let showsFilmStrip = touchMode == .darkroom && !touchFocused && stockStrip != nil
                let stripRoom: CGFloat = showsFilmStrip ? stripHeight : 0
                let fitted = min(geo.size.width, (geo.size.height - stripRoom) * max(aspect, 0.05))
                let hasGutter = (geo.size.width - fitted) / 2 >= 80
                let bottomRail = !touchFocused && !hasGutter
                VStack(spacing: 0) {
                    OwnReads { canvas(cropping: cropping, arranging: LayersStage.shared.arranging(frame.id)) }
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
                            // 配光's answer, then the develop's progress: both over the top of the picture.
                            VStack(spacing: 6) {
                                OwnReads { AutoMeterNotice(session: session) }
                                OwnReads {
                                    if status.busy {
                                        HStack(spacing: 8) {
                                            ProgressView().controlSize(.small)
                                            Text(status.text).font(.caption).lineLimit(1)
                                        }
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .padGlass(in: Capsule()).allowsHitTesting(false)
                                    }
                                }
                            }
                            .padding(6)
                        }
                    if bottomRail {
                        HStack {
                            rail(vertical: false)
                            Spacer()
                            touchFocusButton
                        }
                        .padding(.horizontal, 10).padding(.vertical, 4)
                    }
                    if touchMode == .darkroom && !touchFocused, let stockStrip {
                        HStack(spacing: 0) {
                            if !frame.isComposite {
                                StudioEditorEntry(model: model, frame: frame).padding(.leading, 10)
                            }
                            StockPreviewPanel(session: session, strip: stockStrip, compact: true, crop: nil, filmOnly: true)
                        }.frame(height: stripHeight)
                    }
                }
            }
        } panel: { _ in
            switch touchMode {
            case .darkroom:
                darkroomRail(openLayers: { touchMode = .layers })
            case .finish:
                finishRail()
            case .layers:
                padLayersPanel
            }
        } tools: { opened in
            railPicker(opened: opened)
        }
        .opacity(cropping == nil ? 1 : 0)
        .allowsHitTesting(cropping == nil)
        .accessibilityHidden(cropping != nil)
            if let cropping {
                GeometryReader { geo in
                    CropScreen(frameID: frame.id, target: cropping.target,
                               inline: CropPlacement(columnWidth: padRailWidth(geo.size.width), columnTop: 8, pictureTop: 8),
                               finishes: cropping.finishes)
                        // The negative's crop and the finished picture's are two pages: neither keeps the other's state.
                        .id(cropping.target == .source ? "crop.source" : "crop.finished")
                }
                .transition(.opacity)
            }
        }
        .animation(motion, value: cropping == nil)
        .background(Theme.canvas.ignoresSafeArea())
        // The bar stands aside in full screen and while a crop is open: the crop has its own Cancel and Done.
        .preference(key: PadEditorFocusPreference.self, value: touchFocused || cropping != nil)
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
            MaskTools.shared.putDown()
        }
        .onChange(of: touchMode, initial: true) { _, mode in standOn(mode) }
        .onDisappear {
            touchRailHeld = false
            MaskTools.shared.putDown()
        }
        .onChange(of: LayersStage.shared.arranging(frame.id)) { _, pick in
            if pick != nil { touchMode = .layers; touchFocused = false }
        }
        .layerSheets(session: session, frame: frame)
    }

    /// What the page's surface is under each part of the rail. The canvas, Undo's naming and the keys still read the
    /// surface (冲洗 shows the develop, 编辑 the finished picture with Layer 2), so the darkroom stands on Develop and
    /// the finish on Edit › Adjust. Nothing else of the page's navigation is set: no step picks a panel any more.
    func standOn(_ mode: PadEditorTool) {
        original = false
        if mode != .layers {
            MaskTools.shared.putDown()
            LayersStage.shared.arranging = nil
            if pair == nil { session.pick(row: .film) }
        }
        switch mode {
        case .darkroom, .layers:
            session.show(.develop)
        case .finish:
            session.show(.edit)
            session.pageNavigation.tool = .adjust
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

    /// Whether a part holds anything off its rest: its dot.
    private func railMoved(_ tool: PadEditorTool) -> Bool {
        switch tool {
        case .darkroom: false
        case .finish: AdjustTool.allCases.contains { !session.adjustIsAtRest($0) }
        case .layers: hasExtraLayers
        }
    }

    /// 暗房 · 后期 · 图层, over the rail. A second tap on the part shown folds the rail away, so the picture has the
    /// room; any tap unfolds it.
    private func railPicker(opened: Binding<Bool>) -> some View {
        HStack(spacing: 2) {
            ForEach(PadEditorTool.allCases) { tool in
                let active = opened.wrappedValue && touchMode == tool
                Button {
                    if active {
                        MaskTools.shared.putDown()
                        withAnimation(motion) { opened.wrappedValue = false }
                        return
                    }
                    withAnimation(motion) { opened.wrappedValue = true }
                    touchMode = tool
                } label: {
                    HStack(spacing: 5) {
                        Text(tool.title)
                            .font(.subheadline.weight(active ? .semibold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.85)
                        Circle().fill(Theme.accent).frame(width: 6, height: 6)
                            .opacity(railMoved(tool) && !active ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(active ? Theme.onSelection : Theme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(active ? Theme.selection : Color.clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityHint(active ? L("Hide") : "")
                .accessibilityIdentifier("ipad.editor." + tool.rawValue)
            }
        }
        .padding(4)
        .background(Theme.card.opacity(0.75), in: Capsule())
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}

/// Keep the momentary original separate from the persistent split and original modes. 配光 heads it (Still,
/// 2026-12): 1.x's bar carried it beside Original, reachable whatever the rail shows.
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
            meterButton
            Divider().frame(width: vertical ? 30 : 1, height: vertical ? 1 : 30)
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
            Divider().frame(width: vertical ? 30 : 1, height: vertical ? 1 : 30)
            // 还原为原图 (2026-12-11): everything undone at once, the film off — one step, so Undo above brings it back.
            Button {
                original = false
                comparing = false
                session.revertToOriginal()
            } label: { glyph("arrow.counterclockwise.circle") }
                .disabled(!session.canRevertToOriginal)
                .opacity(session.canRevertToOriginal ? 1 : Theme.disabledOpacity)
                .accessibilityLabel(L("Revert to Original"))
                .accessibilityHint(L("Undoes every adjustment and turns the film off. Undo brings it back."))
                .accessibilityIdentifier("ipad.editor.revertToOriginal")
        }
        .padding(4)
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .padGlass(in: Capsule())
        .fixedSize()
        .onChange(of: scenePhase) { _, phase in if phase != .active { holding = false } }
        .onDisappear { holding = false }
    }

    private var metering: Bool {
        if case .working = session.lightSolveState { return true }
        return false
    }

    private var meterButton: some View {
        Button {
            original = false
            comparing = false
            session.solveLight()
        } label: {
            VStack(spacing: 3) {
                if metering {
                    ProgressView().controlSize(.small).frame(height: 22)
                } else {
                    Image(systemName: "scope").font(.system(size: 20, weight: .medium))
                }
                Text(L("Auto Meter")).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: 60, height: vertical ? 56 : 48)
            .background(Theme.accentFill.opacity(0.24), in: Capsule())
            .contentShape(Capsule())
        }
        .disabled(metering || !session.canSolveLight)
        .opacity(metering || session.canSolveLight ? 1 : Theme.disabledOpacity)
        .accessibilityLabel(L("Auto Meter"))
        .accessibilityHint(session.lightSolveUnavailableReason ?? L("Auto-meter film exposure and apply neutral print filters."))
        .accessibilityIdentifier("ipad.editor.solve")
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

/// The rail's width in an editor this wide: a third of it, from 316 to 372 pt. The inline crop's controls take the
/// same width (`touchEditor`), so the crop replaces the rail where it stood.
private func padRailWidth(_ width: CGFloat) -> CGFloat { min(372, max(316, width * 0.33)) }

/// The rail keeps its width while folded, so a stock or an exposure can be judged in place. The part picker heads
/// it (Build 18's dock was at its foot).
private struct PadEditorArrangement<Canvas: View, Panel: View, Tools: View>: View {
    let mode: PadEditorTool
    let focused: Bool
    @ViewBuilder let canvas: () -> Canvas
    @ViewBuilder let panel: (Bool) -> Panel
    @ViewBuilder let tools: (Binding<Bool>) -> Tools
    @State private var opened = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width >= 680 && geo.size.width > geo.size.height * 1.08
            let width = padRailWidth(geo.size.width)
            let layout = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                canvas().frame(maxWidth: .infinity, maxHeight: .infinity)
                if !focused {
                    VStack(spacing: 0) {
                        VStack(spacing: 0) {
                            tools($opened)
                            if opened {
                                Divider().padding(.horizontal, 12)
                                panel(side)
                                    .frame(height: side ? nil : min(380, geo.size.height * 0.45))
                                    .frame(maxHeight: side ? .infinity : nil, alignment: .top)
                            }
                        }
                        .padGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        if side && !opened { Spacer(minLength: 0) }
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
#endif
