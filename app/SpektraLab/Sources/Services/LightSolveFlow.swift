import Foundation
import Observation

enum LightSolveState: Equatable {
    case idle, working, superseded
    case solved(ev: Double, filters: SolvedFilterPack?, switchedFromCustom: Bool)
    case failed(String)
}

/// One photograph's meter request, from the tap through the single edit that accepts its reading.
@Observable
final class LightSolveFlow {
    private(set) var state: LightSolveState = .idle
    private(set) var request: UUID?

    func begin() -> UUID? {
        guard request == nil else { return nil }
        let id = UUID()
        request = id
        state = .working
        return id
    }

    @discardableResult
    func cancel() -> UUID? {
        let active = request
        request = nil
        state = .idle
        return active
    }

    @discardableResult
    func editChanged(from previous: FrameEdit, to next: FrameEdit, pieceMoved: Bool = false) -> UUID? {
        guard state != .idle, pieceMoved || !Self.sameRecipe(next, as: previous) else { return nil }
        return editChanged()
    }

    @discardableResult
    func editChanged() -> UUID? {
        switch state {
        case .working:
            let active = request
            request = nil
            state = .superseded
            return active
        case .solved, .failed:
            state = .idle
        case .idle, .superseded:
            break
        }
        return nil
    }

    @discardableResult
    func validate(_ id: UUID, matches: Bool) -> Bool {
        guard request == id, state == .working else { return false }
        if !matches { editChanged() }
        return matches
    }

    func finished(_ id: UUID, reading: LightSolveReading, edit: FrameEdit, matches: Bool, apply: (FrameEdit) -> Void) {
        guard validate(id, matches: matches) else { return }
        var next = edit
        let switchedFromCustom = !edit.params.autoExposure
        next.params.autoExposure = true
        if reading.filters != nil {
            next.params.yFilterShift = 0
            next.params.mFilterShift = 0
        }
        // The resulting edit goes through the same save/undo path as a manual edit. It is our own change.
        state = .idle
        if next != edit { apply(next) }
        guard request == id else { return }
        request = nil
        state = .solved(ev: reading.ev, filters: reading.filters, switchedFromCustom: switchedFromCustom)
    }

    func failed(_ id: UUID, reason: String) {
        guard validate(id, matches: true) else { return }
        request = nil
        state = .failed(reason)
    }

    func cancelled(_ id: UUID) {
        guard request == id else { return }
        cancel()
    }

    static func sameRecipe(_ proposed: FrameEdit, as current: FrameEdit) -> Bool {
        let before = DevelopRevision(edit: proposed, pair: nil, sourceDecodes: [:])
        let now = DevelopRevision(edit: current, pair: nil, sourceDecodes: [:])
        return now.isSameEdit(as: before)
    }

    static func prints(_ params: FilmParams, stocks: StockCatalog) -> Bool {
        !stocks.isScanned(params) && !params.digitalIntermediateActive(filmIsPositive: stocks.isSlide(params.filmStock))
    }
}
