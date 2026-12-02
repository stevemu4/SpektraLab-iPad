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
            // Name and choice on one line, its explanation under both, as the switches below lay out: a long
            // label inside the picker pushed the value under the caption, against the left edge.
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(L("Preview size"))
                    Spacer(minLength: 12)
                    Picker(L("Preview size"), selection: $settings.previewLongEdge) {
                        ForEach(Set(DevicePolicy.previewEdges + [settings.previewLongEdge]).sorted(), id: \.self) { edge in
                            Text(verbatim: Fmt.thousands(edge) + " px").tag(edge)
                        }
                    }
                    .labelsHidden()
                }
                Text(L("The size every frame is developed at for the library and the develop page. "
                + "Full size is made when you zoom in past it, and when you export. Applies to frames that arrive from now on. "
                + "Larger sizes take more memory and disk: 3,840 px holds 2.25 times the pixels of 2,560 px, and about 0.6 GB more memory while a picture develops."))
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
            Toggle(isOn: Binding(get: { settings.cropRemapsFrame }, set: {
                settings.cropRemapsFrame = $0
                model.cropRemapsFrameChanged()
            })) {
                captioned(L("Crop re-maps the frame"), L("Whether a crop changes the physical scale of grain and halation. Off — the default, and the physically true answer — a crop shows less of the same negative, so when it fills the picture its grain is enlarged with it. On, the cropped rectangle is the frame: the Film Format describes the crop, so however tight the crop, it has the grain and halation of a whole frame of that size. It applies as you crop, and switching it develops the open picture again. The film's size tops out at 300 mm, which a crop to about an eighth of a 135 frame's long edge reaches. Not under a film edge, where the crop places the picture in the gate."))
            }
            Toggle(isOn: $settings.edrByDefault) {
                captioned(L("Enable EDR by Default"), L("Pictures whose own Extended Dynamic Range was never set follow this, and switching EDR on a picture sets it too, so they show what you chose last. The print keeps its range past paper white. It is never on with Enable HDR by Default: turning one on turns the other off."))
            }
            if HDRDisplays.shared.showsHDR {
                Toggle(isOn: $settings.hdrByDefault) {
                    captioned(L("Enable HDR by Default"), L("Pictures whose own Enable HDR was never set follow this, and switching Enable HDR on a picture sets it too, so they show what you chose last. On an HDR screen their highlights go past white, as the film held them."))
                }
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

    /// A row's name with what it does under it, in small text, as Settings writes its own rows: the Mac
    /// page's captions, so these are already in all four languages.
    private func captioned(_ title: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            Text(caption).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}
#endif
