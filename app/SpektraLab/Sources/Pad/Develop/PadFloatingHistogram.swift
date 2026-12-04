#if !targetEnvironment(macCatalyst)
import SwiftUI

/// Live floating histogram card on the iPad canvas: stays visible while any film, curve or adjustment slider moves.
struct PadFloatingHistogram: View {
    let session: OpenFrameSession
    let exposure: String?
    let close: () -> Void

    @State private var holder = "pad.histogram.\(UUID().uuidString)"
    @State private var location = UnitPoint.topTrailing
    @State private var dragStart: UnitPoint?
    @State private var cardHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let width = min(236, geo.size.width)
            let travelX = max(0, geo.size.width - width)
            let travelY = max(0, geo.size.height - cardHeight)
            card
                .id(session.frameID)
                .frame(width: width)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { value in
                        let start = dragStart ?? location
                        dragStart = start
                        location = UnitPoint(
                            x: travelX > 0 ? min(1, max(0, start.x + value.translation.width / travelX)) : start.x,
                            y: travelY > 0 ? min(1, max(0, start.y + value.translation.height / travelY)) : start.y
                        )
                    }
                    .onEnded { _ in dragStart = nil })
                .offset(x: travelX * location.x, y: travelY * location.y)
        }
    }

    private var card: some View {
        let parts = HistogramPanel.shootingParts(exposure)
        return VStack(spacing: 6) {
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
        .background(Theme.plot.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear { session.layer2.holdHistogram(holder) }
        .onDisappear { session.layer2.releaseHistogram(holder) }
        .modifier(HDRZoneFeed(session: session))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ipad.editor.histogram.card")
    }
}
#endif
