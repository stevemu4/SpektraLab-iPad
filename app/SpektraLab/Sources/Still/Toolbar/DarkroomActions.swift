//  DarkroomActions.swift — 配光 and what it says, for the bar of either platform.
//
//  1.x's top bar carried Process (配光) and Original beside each other, "which came up from the Print section"
//  (`65fcb18a`): the two things a person does between every other move, reachable whatever rail is open. 2.x put the
//  meter in Film & Paper's tray (and, on the iPad, in the Film tray only, Build 15). Still gives it back to the bar.
//
//  - `AutoMeterButton`: one press meters the film's exposure and, where a paper prints it, solves the neutral print
//    filters (`OpenFrameSession.solveLight`, `LightSolveFlow`). Greyed, with the reason as its hint, where it cannot.
//  - `AutoMeterNotice`: what the meter did — metering, the reading and the pack, "settings changed, meter again",
//    or why it could not — as a capsule the host lays over the top of the canvas. It goes by itself six seconds
//    after a reading; the working and the failed states stay until closed.
//
//  The bar's chrome (glass on the iPad, the window's bar on the Mac) is the host's: these draw their content only.

import SwiftUI

struct AutoMeterButton: View {
    let session: OpenFrameSession
    /// Told before metering: the page lets go of the original it was showing.
    var showEdit: () -> Void = {}
    @Environment(\.railDensity) private var density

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
            HStack(spacing: 6) {
                if working {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "scope")
                        .font(density == .touch ? .subheadline.weight(.semibold) : Theme.Font.ui(12, .semibold))
                }
                Text(L("Auto Meter"))
                    .font(density == .touch ? .subheadline.weight(.semibold) : Theme.Font.ui(12.5, .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, density == .touch ? 14 : 10)
            .frame(minHeight: density == .touch ? 44 : 26)
            .foregroundStyle(Theme.onAccent)
            .background(Theme.accentFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(working || !session.canSolveLight)
        .opacity(working || session.canSolveLight ? 1 : Theme.disabledOpacity)
        .help(hint)
        .accessibilityLabel(L("Auto Meter"))
        .accessibilityHint(hint)
        .accessibilityIdentifier("still.bar.autoMeter")
    }
}

struct AutoMeterNotice: View {
    let session: OpenFrameSession
    @Environment(\.railDensity) private var density
    /// The reading this notice was closed on, so the same reading is not shown again; a new one is.
    @State private var dismissed: LightSolveState?

    private var state: LightSolveState { session.lightSolveState }
    private var shown: Bool {
        if case .idle = state { return false }
        return state != dismissed
    }

    var body: some View {
        Group {
            if shown { capsule }
        }
        .animation(.easeOut(duration: 0.18), value: shown)
        .task(id: stateKey) {
            // A reading goes by itself; working, superseded and failed stay until they change or are closed.
            guard case .solved = state else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { dismissed = state }
        }
    }

    /// Changes with every new state, a new reading included.
    private var stateKey: String { String(describing: state) }

    @ViewBuilder private var capsule: some View {
        switch state {
        case .idle:
            EmptyView()
        case .working:
            row(title: L("Metering film exposure…"), detail: nil, icon: nil, working: true)
        case .superseded:
            row(title: L("Settings changed. Meter again."), detail: nil, icon: "arrow.clockwise", retry: true)
        case let .solved(ev, filters, switchedFromCustom):
            let title = L("Metered film exposure") + " " + Fmt.signed(ev, decimals: 2) + " EV"
            let detail = filters.map {
                (StockCatalog.shared.isSilverPrint(session.edit.params) ? L("Paper contrast filters") : L("Neutral print filters"))
                    + "  " + String(format: "C %.1f  M %.1f  Y %.1f", locale: Locale.current, $0.c, $0.m, $0.y)
            }
            row(title: title, detail: detail, icon: "checkmark.circle.fill",
                note: switchedFromCustom ? L("Switched from custom to automatic metering.") : nil)
        case let .failed(message):
            row(title: L("Couldn’t meter this frame"), detail: message, icon: "exclamationmark.circle")
        }
    }

    private func row(title: String, detail: String?, icon: String?, note: String? = nil,
                     working: Bool = false, retry: Bool = false) -> some View {
        let spoken = [title, detail, note].compactMap { $0 }.joined(separator: "\n")
        return HStack(spacing: 8) {
            if working {
                ProgressView().controlSize(.small)
            } else if let icon {
                Image(systemName: icon).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(density == .touch ? .subheadline.weight(.semibold) : Theme.Font.ui(12.5, .semibold))
                if let detail {
                    Text(detail).font(density == .touch ? .footnote.monospacedDigit() : Theme.Font.ui(11).monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                }
                if let note {
                    Text(note).font(density.noteFont).foregroundStyle(Theme.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityIdentifier("still.autoMeter.status")
            if retry {
                Button { session.solveLight() } label: {
                    Text(L("Meter Again"))
                        .font(density == .touch ? .subheadline.weight(.semibold) : Theme.Font.ui(12, .semibold))
                        .padding(.horizontal, 10)
                        .frame(minHeight: density == .touch ? 36 : 22)
                        .background(Theme.text.opacity(0.12), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!session.canSolveLight)
                .accessibilityIdentifier("still.autoMeter.retry")
            }
            Button {
                if working { session.cancelLightSolve() } else { dismissed = state }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: density == .touch ? 13 : 11, weight: .semibold))
                    .frame(width: density.buttonSide, height: density.buttonSide)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(working ? L("Cancel") : L("Close"))
            .accessibilityIdentifier(working ? "still.autoMeter.cancel" : "still.autoMeter.dismiss")
        }
        .foregroundStyle(Theme.text)
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Theme.panel.opacity(0.94), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.rule, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
        .onChange(of: spoken, initial: true) { _, _ in
            if !working, UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: spoken)
            }
        }
    }
}
