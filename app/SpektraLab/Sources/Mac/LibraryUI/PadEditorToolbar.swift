#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadEditorToolbar: View {
    @Environment(AppRouter.self) private var router
    let name: String
    let bar: MacDevelopBar?
    let back: () -> Void
    @State private var showsActions = false
    @State private var afterDismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                Button(action: back) {
                    HStack(spacing: 7) {
                        Image(systemName: "chevron.backward")
                        ViewThatFits(in: .horizontal) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L("Library")).font(.caption.weight(.medium)).foregroundStyle(Theme.secondaryText)
                                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                            }.fixedSize(horizontal: true, vertical: false)
                            Text(L("Library")).font(.subheadline.weight(.semibold))
                        }
                    }
                    .padding(.leading, 13)
                    .padding(.trailing, (bar?.hasPreviousPhoto == true || bar?.hasNextPhoto == true) ? 8 : 13)
                    .frame(minWidth: 50, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(L("Library"))
                .accessibilityValue(name)
                .accessibilityIdentifier("ipad.editor.back")

                if let bar, bar.hasPreviousPhoto || bar.hasNextPhoto {
                    Divider().frame(height: 22)
                    Button(action: bar.previousPhoto) {
                        Image(systemName: "chevron.left")
                            .font(.footnote.weight(.semibold))
                            .frame(width: 44, height: 48)
                            .contentShape(Rectangle())
                    }
                    .disabled(!bar.hasPreviousPhoto)
                    .opacity(bar.hasPreviousPhoto ? 1 : Theme.disabledOpacity)
                    .accessibilityLabel(L("Previous photo"))
                    .accessibilityIdentifier("ipad.editor.previousPhoto")

                    Button(action: bar.nextPhoto) {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .frame(width: 44, height: 48)
                            .contentShape(Rectangle())
                    }
                    .disabled(!bar.hasNextPhoto)
                    .opacity(bar.hasNextPhoto ? 1 : Theme.disabledOpacity)
                    .accessibilityLabel(L("Next photo"))
                    .accessibilityIdentifier("ipad.editor.nextPhoto")
                }
            }
            .padGlass(in: Capsule(), interactive: true)

            Spacer(minLength: 0)

            if let bar {
                Button {
                    finishInput()
                    bar.toggleHistogram()
                } label: {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(bar.histogramShown ? Theme.onSelection : Theme.text)
                        .frame(width: 44, height: 44)
                        .background(bar.histogramShown ? Theme.selection : Color.clear, in: Circle())
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .padGlass(in: Circle(), interactive: true)
                .accessibilityLabel(L("Histogram"))
                .accessibilityAddTraits(bar.histogramShown ? .isSelected : [])
                .accessibilityIdentifier("ipad.editor.histogram")
            }

            Button {
                finishInput()
                showsActions = true
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 18, weight: .medium))
                    .frame(width: 48, height: 48).contentShape(Circle())
            }
            .padGlass(in: Circle(), interactive: true)
            .disabled(bar == nil)
            .accessibilityLabel(L("Edit actions")).accessibilityIdentifier("ipad.editor.more")
            .popover(isPresented: $showsActions, arrowEdge: .top) {
                if let bar {
                    PadEditorActions(bar: bar, close: { showsActions = false }, choose: { action in
                        afterDismiss = action
                        showsActions = false
                    })
                    .presentationCompactAdaptation(.popover)
                    .onDisappear {
                        let next = afterDismiss
                        afterDismiss = nil
                        if let next { DispatchQueue.main.async { next() } }
                    }
                }
            }
            saveCapsule
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .frame(minHeight: 58)
    }

    private func finishInput() {
        guard MacKeyFocus.editingField != nil || MacKeyFocus.commitEditing != nil else { return }
        MacKeyFocus.commitEditing?.finish()
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private var saveCapsule: some View {
        HStack(spacing: 0) {
            Button {
                guard let bar else { return }
                finishInput()
                bar.saveToPhotos()
            } label: {
                Label(L("Save to Photos"), systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .padding(.leading, 16).padding(.trailing, 12)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("ipad.editor.saveToPhotos")
            Rectangle().fill(Theme.onAccent.opacity(0.22)).frame(width: 1, height: 22)
            Button { finishInput(); bar?.export() } label: {
                Image(systemName: "chevron.down").font(.footnote.weight(.bold))
                    .frame(width: 44, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel(L("Export options"))
            .accessibilityIdentifier("ipad.editor.export")
        }
        .foregroundStyle(Theme.onAccent)
        .background(Theme.accentFill, in: Capsule())
        .disabled(bar == nil)
        .opacity(bar == nil ? Theme.disabledOpacity : 1)
    }
}

private struct PadEditorActions: View {
    let bar: MacDevelopBar
    let close: () -> Void
    let choose: (@escaping () -> Void) -> Void
    @Environment(AppSettings.self) private var settings
    @AppStorage("still.filmstrip.shown") private var filmstripShown = true
    @State private var showsGamut = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if showsGamut {
                    Button { showsGamut = false } label: {
                        Image(systemName: "chevron.backward")
                            .frame(width: 44, height: 46).contentShape(Rectangle())
                    }
                    .accessibilityLabel(L("Back"))
                }
                Text(showsGamut ? L("Canvas Colour Space") : L("Edit actions"))
                    .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                Button(action: close) {
                    Image(systemName: "xmark").font(.subheadline.weight(.semibold))
                        .frame(width: 46, height: 46).contentShape(Rectangle())
                }
                .accessibilityLabel(L("Close"))
                .accessibilityIdentifier("ipad.editor.actions.close")
            }
            .padding(.leading, showsGamut ? 2 : 16)
            .padding(.trailing, 4)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    if showsGamut {
                        ForEach(CanvasGamut.allCases) { gamut in
                            row(gamut.title, icon: "circle.grid.cross", id: "gamut." + gamut.rawValue,
                                selected: settings.canvasGamut == gamut) {
                                choose { settings.canvasGamut = gamut }
                            }
                        }
                    } else {
                        row(L("Original", as: "the picture"), icon: "photo", id: "original",
                            selected: bar.originalOn, enabled: bar.compareEnabled) { choose(bar.toggleOriginal) }
                        row(filmstripShown ? L("Hide the filmstrip") : L("Show the filmstrip"),
                            icon: "film", id: "filmstrip") { choose { filmstripShown.toggle() } }
                        row(L("Edit History…"), icon: "clock.arrow.circlepath", id: "history") {
                            choose(bar.history)
                        }
                        Divider()
                        row(L("Presets"), icon: "slider.horizontal.3", id: "presets") { choose(bar.presets) }
                        row(L("Copy Settings"), icon: "doc.on.doc", id: "copy") { choose(bar.copySettings) }
                        row(L("Paste Settings"), icon: "doc.on.clipboard", id: "paste", enabled: bar.pasteEnabled) { choose(bar.paste) }
                        row(L("Reset") + (bar.resetTitle.map { " " + $0 } ?? ""), icon: "arrow.counterclockwise",
                            id: "reset", enabled: bar.resetEnabled) { choose(bar.reset) }
                        Divider()
                        row(L("Canvas Colour Space"), icon: "circle.grid.cross", id: "gamut", disclosure: true) {
                            showsGamut = true
                        }
                        row(L("Settings"), icon: "gearshape", id: "settings") { choose(bar.settings) }
                    }
                }
                .padding(.horizontal, 6)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .frame(minWidth: 250, idealWidth: 300, maxWidth: 320,
               minHeight: 180, idealHeight: showsGamut ? 250 : 494, maxHeight: showsGamut ? 250 : 494)
    }

    private func row(_ title: String, icon: String, id: String, selected: Bool = false,
                     enabled: Bool = true, disclosure: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 23)
                Text(title).font(.body).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if selected { Image(systemName: "checkmark").font(.subheadline.weight(.semibold)) }
                if disclosure { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)) }
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityIdentifier("ipad.editor." + id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
