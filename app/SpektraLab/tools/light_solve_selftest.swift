import Foundation

/// The app chooses the solve target, guards its request and prepares the edit. Supply
/// deterministic engine readings here, and record its actual commit with the app's undo model.
@main
struct LightSolveSelftest {
    private static let colour = SolvedFilterPack(c: 0, m: 48.2, y: 50.7)
    private static let silver = SolvedFilterPack(c: 0, m: 0, y: 68)

    private var failures = 0

    mutating func check(_ outcome: Bool, _ message: String) {
        if !outcome { failures += 1; print("FAIL " + message) }
    }

    private func photo(_ film: String, _ paper: String, _ stock: StockCatalog) -> FrameEdit {
        var edit = FrameEdit.default
        edit.params.load(film: film, catalog: stock)
        _ = edit.params.print(on: paper, catalog: stock)
        edit.params.autoExposure = false
        edit.params.exposureCompensationEV = 1.25
        edit.params.printBrightnessStops = -0.75
        edit.params.yFilterShift = -0.28
        edit.params.mFilterShift = 0.39
        edit.adjustments.contrast = 14
        return edit
    }

    private mutating func result(_ title: String, _ original: FrameEdit, _ filters: SolvedFilterPack?,
                                 _ catalog: StockCatalog) {
        let prints = LightSolveFlow.prints(original.params, stocks: catalog)
        check(prints == (filters != nil), title + ": selects correct engine target")
        let reading = LightSolveReading(ev: 1.875, filters: filters)
        let flow = LightSolveFlow()
        guard let id = flow.begin() else { check(false, title + ": begins"); return }
        check(flow.state == .working && flow.begin() == nil, title + ": only one request is active")
        var saved = original
        var history = EditHistory<FrameEdit>()
        var count = 0
        flow.finished(id, reading: reading, edit: saved, matches: true) { next in
            count += 1
            _ = history.record(from: saved, to: next)
            saved = next
        }
        var expected = original
        expected.params.autoExposure = true
        if filters != nil { expected.params.yFilterShift = 0; expected.params.mFilterShift = 0 }
        check(saved == expected, title + ": preserves compensation, print brightness and every unrelated field")
        check(count == 1 && history.count == 1, title + ": exactly one undo step")
        check(flow.state == .solved(ev: reading.ev, filters: filters, switchedFromCustom: true),
              title + ": success reports the reading, correct filters and the custom→automatic switch")
        check(history.undo() == original && !history.canUndo && history.redo() == expected,
              title + ": one undo restores both offsets and manual exposure; redo restores all changes")

        guard let repeatID = flow.begin() else { check(false, title + ": can repeat"); return }
        flow.finished(repeatID, reading: reading, edit: saved, matches: true) { next in
            _ = history.record(from: saved, to: next)
            saved = next
        }
        check(flow.state == .solved(ev: reading.ev, filters: filters, switchedFromCustom: false),
              title + ": no transition message when exposure was already automatic")
        check(history.count == 1 && saved == expected, title + ": repeating preserves history")
        print("Checked " + title)
    }

    private mutating func staleEditing(_ original: FrameEdit) {
        let flow = LightSolveFlow()
        guard let id = flow.begin() else { check(false, "begin edit race"); return }
        var edited = original
        edited.adjustments.contrast += 5
        let cancelled = flow.editChanged(from: original, to: edited)
        check(cancelled == id && flow.state == .superseded, "changing contrast immediately invalidates the active request")
        var history = EditHistory<FrameEdit>()
        _ = history.record(from: original, to: edited)
        var saved = edited
        var commits = 0
        let commit: (FrameEdit) -> Void = { next in
            commits += 1
            _ = history.record(from: saved, to: next)
            saved = next
        }
        let reading = LightSolveReading(ev: 1.5, filters: Self.colour)
        flow.finished(id, reading: reading, edit: saved, matches: false, apply: commit)
        check(flow.state == .superseded && commits == 0 && saved == edited && history.count == 1,
              "an in-flight edit shows superseded; a late result never overwrites it or creates history")

        guard let retry = flow.begin() else { check(false, "retry after superseded"); return }
        flow.finished(id, reading: reading, edit: saved, matches: true, apply: commit)
        check(flow.state == .working && commits == 0, "a late old result cannot complete the retry")
        flow.finished(retry, reading: reading, edit: saved, matches: true, apply: commit)
        guard case let .solved(ev, filters, _) = flow.state else { check(false, "retry returns a reading"); return }
        check(ev == reading.ev && filters == reading.filters && commits == 1 && history.undo() == edited,
              "retry applies to the edited frame and undoes to it")
    }

    private mutating func changedBack(_ original: FrameEdit) {
        let flow = LightSolveFlow()
        guard let id = flow.begin() else { check(false, "begin changed-back check"); return }
        var modified = original
        modified.params.exposureCompensationEV += 0.5
        _ = flow.editChanged(from: original, to: modified)
        _ = flow.editChanged(from: modified, to: original)
        check(flow.state == .superseded && flow.request == nil,
              "restoring the original parameter value does not revive its superseded request")
        var saved = original
        var commits = 0
        let reading = LightSolveReading(ev: 2, filters: Self.colour)
        // The current recipe matches the old request again. Its cancelled identity must still win.
        flow.finished(id, reading: reading, edit: original, matches: true) { next in
            commits += 1
            saved = next
        }
        check(flow.state == .superseded && commits == 0 && saved == original,
              "a late reply after an edit and its reversal writes nothing")
    }

    private mutating func stalePhotoAndCancellation(_ original: FrameEdit) {
        let flow = LightSolveFlow()
        let reading = LightSolveReading(ev: -0.375, filters: Self.colour)
        var commits = 0
        guard let beforeSubmit = flow.begin() else { check(false, "begin preflight"); return }
        check(!flow.validate(beforeSubmit, matches: false) && flow.state == .superseded,
              "photo mismatch before submit reports superseded")
        guard let afterSubmit = flow.begin() else { check(false, "begin postflight"); return }
        flow.finished(afterSubmit, reading: reading, edit: original, matches: false) { _ in commits += 1 }
        check(flow.state == .superseded && commits == 0, "a photo replaced before the reply is never edited")
        _ = flow.cancel()
        check(flow.state == .idle, "explicit dismissal closes superseded feedback")
        guard let cancelled = flow.begin() else { check(false, "begin cancellation"); return }
        _ = flow.cancel()
        flow.finished(cancelled, reading: reading, edit: original, matches: true) { _ in commits += 1 }
        check(flow.state == .idle && commits == 0, "explicit cancellation ignores a late result")
    }

    private mutating func reports(_ original: FrameEdit) {
        var reported = original
        reported.solvedEV = -0.525
        reported.decode.temperature = 4280
        reported.decode.tint = 8
        reported.rawExposureFacts = .init(sourcePath: "test.dng", treatment: .sourceReferencePlusOne,
                                          decoderVersion: "test", baselineExposureEV: 0.2, initialExposureEV: 0.5,
                                          initialShadowBias: 0, appliedExposureEV: 1, appliedShadowBias: 0)
        let flow = LightSolveFlow()
        guard let id = flow.begin() else { check(false, "begin readback"); return }
        let cancelled = flow.editChanged(from: original, to: reported)
        check(reported != original && cancelled == nil && flow.state == .working && flow.request == id,
              "meter, RAW and As Shot readback keep the same request working")
        var saved: FrameEdit?
        let reading = LightSolveReading(ev: 1.0, filters: Self.colour)
        flow.finished(id, reading: reading, edit: reported, matches: LightSolveFlow.sameRecipe(reported, as: original)) { saved = $0 }
        check(flow.state == .solved(ev: 1, filters: Self.colour, switchedFromCustom: false)
              && saved?.rawExposureFacts == reported.rawExposureFacts && saved?.solvedEV == reported.solvedEV
              && saved?.decode == reported.decode, "valid result commits with intervening camera reports intact")
    }

    mutating func run(_ stocks: StockCatalog) {
        let color = photo("fujifilm_pro_400h", "fujifilm_crystal_archive_typeii", stocks)
        let bw = photo("ilford_hp5_plus_400", "ilford_multigrade_iv_rc", stocks)
        check(stocks.isSilverPrint(bw.params) && !stocks.isSilverPrint(color.params), "uses real colour and silver materials")
        var scan = color
        scan.params.scanFilm = true
        result("colour negative on colour paper", color, Self.colour, stocks)
        result("silver negative on silver paper", bw, Self.silver, stocks)
        result("negative scanned without paper", scan, nil, stocks)
        staleEditing(color)
        changedBack(color)
        stalePhotoAndCancellation(color)
        var alreadyMetered = color
        alreadyMetered.params.autoExposure = true
        reports(alreadyMetered)
    }

    static func main() {
        guard CommandLine.arguments.count == 2,
              let stocks = StockCatalog(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])) else {
            print("Missing StockCatalog.json"); exit(2)
        }
        var tests = Self()
        tests.run(stocks)
        guard tests.failures == 0 else { print("Light solve: \(tests.failures) failed"); exit(1) }
        print("Light solve: all checks passed")
    }
}
