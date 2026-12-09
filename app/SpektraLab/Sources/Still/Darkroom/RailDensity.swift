//  RailDensity.swift — how tightly a Still rail is drawn: the Mac's pointer or the iPad's finger.
//
//  Still's darkroom and finish rails are written once and placed twice: the Mac's left and right rails
//  (1.x v4's "Film and Print" and "Parameters"), the iPad's one rail. What differs between the two is
//  only how big a row has to be to be hit, and the type that goes with it. A view reads it from the
//  environment (`\.railDensity`); the default is the platform's own, so a host sets it only to draw the
//  other one (a debug preview).

import SwiftUI

enum RailDensity: Sendable {
    /// A pointer: Edit's 28 pt rows, the column's 12.5 pt type.
    case mac
    /// A finger: the HIG's 44 pt rows, the system's text styles so Dynamic Type reaches them.
    case touch

    static var platform: RailDensity {
        #if targetEnvironment(macCatalyst)
        return .mac
        #else
        return .touch
        #endif
    }

    /// A row that is tapped or clicked: a stock in a list, the crop's row.
    var rowHeight: CGFloat { self == .touch ? 44 : 28 }
    /// The group titles inside a list (负片, 正片 …).
    var groupHeight: CGFloat { self == .touch ? 30 : 22 }
    /// The square a row's own button (a reset, a star) is drawn in.
    var buttonSide: CGFloat { self == .touch ? 44 : 22 }

    func rowFont(selected: Bool) -> Font {
        switch self {
        case .touch: .body.weight(selected ? .semibold : .regular)
        case .mac: Theme.Font.ui(12.5, selected ? .semibold : .medium)
        }
    }

    var groupFont: Font {
        switch self {
        case .touch: .footnote.weight(.semibold)
        case .mac: Theme.Font.ui(11, .semibold)
        }
    }

    var noteFont: Font {
        switch self {
        case .touch: .footnote
        case .mac: Theme.Font.ui(11)
        }
    }
}

private struct RailDensityKey: EnvironmentKey {
    static let defaultValue = RailDensity.platform
}

extension EnvironmentValues {
    var railDensity: RailDensity {
        get { self[RailDensityKey.self] }
        set { self[RailDensityKey.self] = newValue }
    }
}
