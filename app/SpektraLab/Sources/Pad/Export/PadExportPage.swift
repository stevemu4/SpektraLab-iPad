#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadExportPage<Proof: View, Actions: View>: View {
    @Binding var recipe: ExportRecipe
    @Binding var alsoSave: Bool
    let frames: [LibraryFrame]
    let subtitle: String
    let folder: URL?
    let estimate: Int64?
    let shownName: String?
    let sizeDetail: String
    let sampleName: String
    let busy: Bool
    let close: () -> Void
    let chooseFolder: () -> Void
    @ViewBuilder let proof: () -> Proof
    @ViewBuilder let actions: () -> Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if geo.size.width >= 850 && geo.size.width > geo.size.height && !typeSize.isAccessibilitySize {
                    HStack(spacing: 0) {
                        proof()
                        Divider()
                        panel.frame(width: min(440, geo.size.width * 0.39))
                    }
                } else {
                    VStack(spacing: 0) {
                        proof().frame(height: geo.size.height * (typeSize.isAccessibilitySize ? 0.22 : 0.32))
                        Divider()
                        panel
                    }
                }
            }
            .background(Theme.background)
            .padIOTitle(L("Export"), subtitle: subtitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: close) { Label(L("Close"), systemImage: "xmark") }
                        .accessibilityIdentifier("ipad.export.close")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var panel: some View {
        Group {
            if #available(iOS 26, *) {
                optionsForm
                    .scrollEdgeEffectStyle(.soft, for: .bottom)
                    .safeAreaBar(edge: .bottom, spacing: 0) { actionBar }
            } else {
                optionsForm.safeAreaInset(edge: .bottom, spacing: 0) { actionBar.background(Theme.panel) }
            }
        }
        .background(Theme.panel)
    }

    private var actionBar: some View {
        actions().padding(.horizontal, 14).padding(.vertical, 8)
    }

    private var optionsForm: some View {
        Form {
            Section {
                Picker(L("Save to"), selection: $recipe.destination) {
                    ForEach(ExportRecipe.Destination.allCases, id: \.self) { Text($0.shownTitle).tag($0) }
                }.pickerStyle(.segmented)
                if recipe.destination == .files {
                    Toggle(L("Also save to Photos"), isOn: $alsoSave).accessibilityIdentifier("ipad.export.photos")
                    Button(action: chooseFolder) {
                        LabeledContent(L("Folder"), value: folder.map { MacExportFolder.place($0) } ?? L("Choose a Folder…"))
                            .foregroundStyle(.primary, .secondary)
                    }.accessibilityIdentifier("mac.export.folder")
                }
            } header: { Text(L("Save to")) }
            Section {
                Picker(L("Format"), selection: $recipe.format) {
                    ForEach(ExportRecipe.Format.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.menu)
                if recipe.format.takesQuality {
                    LabeledContent(L("Quality")) {
                        HStack(spacing: 8) {
                            Slider(value: Binding(get: { Double(recipe.quality) }, set: { recipe.quality = Int($0) }),
                                   in: 1...100, step: 1)
                                .accessibilityLabel(L("Quality")).accessibilityIdentifier("ipad.export.quality")
                            Text(recipe.quality.formatted()).monospacedDigit().fixedSize()
                                .accessibilityIdentifier("ipad.export.qualityValue")
                        }
                    }
                }
                NavigationLink {
                    ExportSizePage(frames: frames, size: $recipe.size, backTitle: L("Export"), nativeNavigation: true)
                } label: { LabeledContent(L("Size"), value: ExportWords.short(recipe.size)) }
                Picker(L("Colour"), selection: $recipe.colour) {
                    ForEach(ExportRecipe.Colour.allCases, id: \.self) { Text($0.fullName).tag($0) }
                }.pickerStyle(.menu)
            } footer: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(sizeDetail)
                    // Said once it is measured: before that a dash read as "no size".
                    if let estimate { Text(L("Estimated file size: \(Fmt.fileSize(estimate))")) }
                    if let shownName { Text(L("For \(shownName), the picture shown")) }
                    if recipe.mayBand { Text(L("In 8 bits ProPhoto can band in smooth tones")) }
                }.font(.footnote)
            }
            Section {
                NavigationLink {
                    PadExportOptions(recipe: $recipe, sampleName: sampleName)
                } label: { Text(L("More export options")) }
                .accessibilityIdentifier("ipad.export.options")
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
        .contentMargins(.horizontal, 14, for: .scrollContent)
        .disabled(busy)
    }
}

struct PadExportActions: View {
    let run: MacExportRun
    let busy: Bool
    let canStart: Bool
    let finished: Bool
    let title: String
    let summary: String
    let refusal: String?
    let start: () -> Void
    let stop: () -> Void
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if busy {
                if run.isRunning {
                    ProgressView(value: run.fraction, total: 1) {
                        Text(L("Exporting") + " " + run.countText).font(.subheadline.monospacedDigit())
                    }
                    if let current = run.current { Text(current.name).lineLimit(1).truncationMode(.middle).font(.footnote) }
                } else { ProgressView(L("Exporting")) }
                Button(action: stop) { Text(run.isRunning ? L("Pause and keep progress") : L("Stop")).frame(maxWidth: .infinity) }
                    .padSettingsSecondary().disabled(run.stopping).accessibilityIdentifier("ipad.export.stop")
            } else {
                if run.isFinished {
                    Text(summary).font(.footnote)
                    if run.photosSaved > 0 {
                        Text(L("Saved to Photos: \(run.photosSaved).")).font(.footnote)
                    }
                    if run.photosOutsideAlbum > 0 {
                        Text(L("\(run.photosOutsideAlbum) saved to Photos outside the Still album.")).font(.footnote)
                    }
                    if let problem = run.photosProblem {
                        Text(L("\(run.photosMissed) saved only in the export folder.") + " " + photoFailure(problem)).font(.footnote)
                    }
                    ForEach(run.problems.prefix(5)) { line in
                        Text(line.name + Fmt.dot + (line.problem ?? "")).font(.footnote).foregroundStyle(Theme.danger)
                    }
                    if run.problems.count > 5 { Text(L("\(run.problems.count - 5) more")).font(.footnote) }
                }
                if let refusal { Text(L(shown: refusal)).font(.footnote).foregroundStyle(Theme.danger) }
                Button(action: finished ? done : start) { Text(finished ? L("Done") : title).frame(maxWidth: .infinity) }
                    .padSettingsPrimary().disabled(!finished && !canStart)
                    .accessibilityIdentifier(finished ? "ipad.export.done" : "ipad.export.run")
            }
        }.controlSize(.large)
    }

    private func photoFailure(_ reason: String) -> String {
        // The shared export run stores its localized message. Map this one legacy message at display time.
        if reason == L("Allow SpektraLab to add photos in Settings.") {
            return L("Allow Still to add photos in Settings.")
        }
        return reason
    }
}
#endif
