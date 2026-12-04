#if !targetEnvironment(macCatalyst)
import SwiftUI

/// Live floating histogram card on the iPad canvas: stays visible while any film, curve or adjustment slider moves.
struct PadFloatingHistogram: View {
    let session: OpenFrameSession
    let exposure: String?
    let close: () -> Void

    @State private var holder = "pad.histogram.\(UUID().uuidString)"
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize?

    var body: some View {
        let parts = HistogramPanel.shootingParts(exposure)
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(L("Histogram"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 4)
                if !parts.isEmpty {
                    Text(parts.joined(separator: " · "))
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                }
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Close"))
                .accessibilityIdentifier("ipad.editor.histogram.close")
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .padding(.top, 4)

            HistogramPlot(h: session.layer2.histogram, zone: session.hdrZone.zone, style: .captureOne, labelSize: 10)
                .frame(height: 76)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
        }
        .frame(width: 236)
        .background(Theme.plot.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .offset(offset)
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    let base = dragStart ?? offset
                    dragStart = base
                    offset = CGSize(width: base.width + value.translation.width,
                                    height: base.height + value.translation.height)
                }
                .onEnded { _ in dragStart = nil }
        )
        .onAppear {
            let session = session, holder = holder
            AfterFrame.run(after: 1) {
                if session.isHeld { session.layer2.holdHistogram(holder) }
            }
        }
        .onDisappear {
            session.layer2.releaseHistogram(holder)
        }
        .modifier(HDRZoneFeed(session: session))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ipad.editor.histogram.card")
    }
}
#endif
