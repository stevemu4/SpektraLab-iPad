#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadSettingsDevelop: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppServices.self) private var model
    private let catalog = StockCatalog.shared

    private var film: Binding<String> {
        Binding(get: { settings.newFrameFilm ?? "" }, set: { id in
            if id.isEmpty {
                settings.newFrameFilm = nil
                settings.newFramePaper = nil
            } else {
                var pair = newPair
                pair.load(film: id)
                keep(pair)
            }
        })
    }

    private var newPair: StockPair {
        let stocks = settings.newFrameStocks
        return StockPair(film: stocks.film, paper: stocks.paper)
    }

    private func keep(_ pair: StockPair) {
        settings.newFramePaper = pair.paper
        settings.newFrameFilm = pair.film
    }

    var body: some View {
        Form { rows }
    }

    @ViewBuilder private var rows: some View {
        @Bindable var settings = settings
        let pair = newPair
        Section {
            Picker(L("Film"), selection: film) {
                Text(L("Last used")).tag("")
                ForEach(catalog.films) { stock in Text(verbatim: stock.shortName).tag(stock.id) }
            }
            Picker(L("Paper"), selection: Binding(get: { newPair.paper }, set: { id in
                var pair = newPair
                if pair.print(on: id) { keep(pair) }
            })) {
                ForEach(catalog.papers) { stock in
                    Text(verbatim: stock.shortName).tag(stock.id)
                        .disabled(catalog.whyNotPrinted(film: pair.film, on: stock.id) != nil)
                }
            }
            .disabled(catalog.isSlide(pair.film))
        } header: {
            Text(L("New frames"))
        } footer: {
            Text(catalog.isSlide(pair.film) ? L("Slide film is scanned directly.")
                : L("A frame keeps the pair it arrived with; change it on the develop page.")).font(.footnote)
        }
        Section(L("Develop")) {
            Picker(L("Preview size"), selection: $settings.previewLongEdge) {
                ForEach(Set(DevicePolicy.previewEdges + [settings.previewLongEdge]).sorted(), id: \.self) { edge in
                    Text(verbatim: Fmt.thousands(edge) + " px").tag(edge)
                }
            }
            Toggle(L("Crop re-maps the frame"), isOn: Binding(get: { settings.cropRemapsFrame }, set: {
                settings.cropRemapsFrame = $0
                model.cropRemapsFrameChanged()
            }))
            Toggle(L("Enable EDR by Default"), isOn: $settings.edrByDefault)
            if HDRDisplays.shared.showsHDR {
                Toggle(L("Enable HDR by Default"), isOn: $settings.hdrByDefault)
            }
            if FeatureFlags.backgroundFinish {
                Toggle(L("Finish in the background"), isOn: $settings.finishInBackground)
            }
        }
        Section {
            LabeledContent(L("Body"), value: L("No. \(settings.bodySeed)"))
            Button(L("Another camera body")) { settings.anotherBody() }
                .padSettingsSecondary()
        } header: {
            Text(L("Film Edge"))
        } footer: {
            Text(L("New film edges use this camera body.")).font(.footnote)
        }
        .pickerStyle(.menu)
    }
}
#endif
