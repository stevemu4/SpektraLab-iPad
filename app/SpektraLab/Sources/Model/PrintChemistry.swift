//  PrintChemistry.swift — 相纸显影: how the paper is developed (the owner, 2026-12-11).
//
//  spektrafilm's print chemistry (`PrintCurvesMorphParams`, its GUI's *Chemistry* group, 2026-05-26) re-shapes the
//  paper's fitted density curves before they are baked. The engine has carried it since the port
//  (`curves.cpp::print_curves_morph`); Still puts it on the wire (`print_morph_active` …, API-SPEC §26) and on the
//  darkroom rail under the paper (`PaperDevelopmentGroup`). What each control moves was measured on Kodak Supra
//  Endura (green layer, 2026-12-11):
//
//  - **Contrast** (`gamma_factor`): the whole curve steeper or flatter — a harder or softer paper grade.
//  - **Highlights** (`gamma_factor_fast`): the fast sub-layer, which forms density first, at the low exposures a
//    dense negative gives: the print's light tones. Up, they clear and separate; down, they grey.
//  - **Shadows** (`gamma_factor_slow`): the mid and slow sub-layers, at the high exposures: the print's dark tones.
//    Up, they go deeper.
//  - **Red, Green, Blue**: the same gamma, one colour layer at a time — a cast that moves with tone, which the
//    enlarger's filtration (a cast at every tone) cannot make.
//  - **Developer Exhaustion**: a tired developer — the shoulder pulled down, the blacks weaker, while a common
//    offset keeps mid-grey where it was.
//
//  Gammas are 0.5…2 and exhaustion 0…1, the reference GUI's ranges. At the standard (every gamma 1, no exhaustion)
//  the switch goes off on the wire, so a frame that never touched it renders as it always did. Nothing here applies
//  where nothing is printed: a slide, a scanned film, the Digital Intermediate (the engine skips the paper there).

import Foundation

struct PrintChemistry: Codable, Equatable, Sendable {
    var contrast: Double = 1
    var highlights: Double = 1
    var shadows: Double = 1
    var red: Double = 1
    var green: Double = 1
    var blue: Double = 1
    var exhaustion: Double = 0

    static let gammaRange: ClosedRange<Double> = 0.5...2
    static let exhaustionRange: ClosedRange<Double> = 0...1

    /// Every control at its rest: the paper as its data sheet develops it.
    var isStandard: Bool { self == PrintChemistry() }
    /// Any of the three colour layers off its rest.
    var byChannel: Bool { red != 1 || green != 1 || blue != 1 }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case contrast, highlights, shadows, red, green, blue, exhaustion
    }

    /// Every key optional, so a field added later does not reject a sidecar written before it.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1
        highlights = try c.decodeIfPresent(Double.self, forKey: .highlights) ?? 1
        shadows = try c.decodeIfPresent(Double.self, forKey: .shadows) ?? 1
        red = try c.decodeIfPresent(Double.self, forKey: .red) ?? 1
        green = try c.decodeIfPresent(Double.self, forKey: .green) ?? 1
        blue = try c.decodeIfPresent(Double.self, forKey: .blue) ?? 1
        exhaustion = try c.decodeIfPresent(Double.self, forKey: .exhaustion) ?? 0
    }
}
