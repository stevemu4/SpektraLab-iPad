#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadSettingsDevelop: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppServices.self) private var model
    var body: some View {
        Form { rows }
    }

    @ViewBuilder private var rows: some View {
        @Bindable var settings = settings
        Section(L("New frames")) {
            LabeledContent(L("Film"), value: L("No Film"))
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
