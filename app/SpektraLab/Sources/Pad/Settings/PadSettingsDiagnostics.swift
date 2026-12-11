#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadSettingsDiagnostics: View {
    private struct Archive: Identifiable {
        let url: URL
        var id: URL { url }
    }

    @Environment(AppServices.self) private var model
    @Environment(Diagnostics.self) private var diagnostics
    @State private var archive: Archive?
    @State private var failed = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in Form { rows } }
            .sheet(item: $archive) { value in SystemShareSheet(items: [value.url]) }
            .alert(L("The log archive could not be created."), isPresented: $failed) { Button(L("OK"), role: .cancel) {} }
    }

    @ViewBuilder private var rows: some View {
        Section {
            Button(diagnostics.isPacking ? L("Making the Zip") : L("Export Log Zip")) {
                Task {
                    guard let url = await diagnostics.makeZip() else { failed = true; return }
                    let shareURL = url.deletingLastPathComponent().appendingPathComponent("Still-diagnostics.zip")
                    do {
                        try? FileManager.default.removeItem(at: shareURL)
                        try FileManager.default.moveItem(at: url, to: shareURL)
                        archive = Archive(url: shareURL)
                    } catch { failed = true }
                }
            }
            .padSettingsPrimary()
            .disabled(!diagnostics.keepsLog || diagnostics.isPacking)
            .accessibilityIdentifier("pad.settings.log.export")
        } header: {
            Text(L("Log"))
        } footer: {
            Text(L("Logs stay on this iPad for seven days. Export a ZIP to share them yourself.")).font(.footnote)
        }

        Section(L("This build")) {
            LabeledContent(L("Version"), value: PadBuildName.version)
            LabeledContent(L("Engine"), value: model.darkroom.failure != nil ? L("Unavailable")
                           : model.engine.makesPictures ? "Metal" : L("Simulated: this build develops no picture"))
            LabeledContent(L("Available memory"), value: Fmt.fileSize(Int64(MemoryProbe.read().phoneHeadroom)))
            LabeledContent(L("Memory budget"), value: Fmt.fileSize(Int64(model.scheduler.budgetNow().budget.bytes)))
        }
        Section(L("What the log holds")) {
            Text(L("Device and app versions, language, memory, temperature and power conditions."))
            Text(L("Library counts, film and paper choices, rendering and export times, errors and crash reports."))
        }
        Section(L("Never in it")) { Text(DiagnosticsPage.never) }
    }
}
#endif
