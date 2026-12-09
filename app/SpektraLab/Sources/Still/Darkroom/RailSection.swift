//  RailSection.swift — one folding section of a Still rail.
//
//  The column's own folding header (`ColumnSectionHeader`: the hairline, the chevron, the name, and at the right
//  what the section reads or switches), so a Still section folds exactly as Decode, 尺寸, 片边 and 效果 already do
//  beside it. The fold is kept across launches, one key a section (`still.rail.<id>.folded`), and is the same on a
//  Mac and an iPad of the same install — a person who folds Paper away wants it folded.

import SwiftUI

struct RailSection<Accessory: View, Content: View>: View {
    let title: String
    let id: String
    var rule = true
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var content: () -> Content
    @AppStorage private var folded: Bool

    init(title: String, id: String, rule: Bool = true, foldedByDefault: Bool = false,
         @ViewBuilder accessory: @escaping () -> Accessory,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.id = id
        self.rule = rule
        self.accessory = accessory
        self.content = content
        _folded = AppStorage(wrappedValue: foldedByDefault, "still.rail.\(id).folded")
    }

    var body: some View {
        VStack(spacing: 0) {
            ColumnSectionHeader(title: title, folded: folded, id: "still." + id, rule: rule,
                                toggleFold: { folded.toggle() }) {
                accessory()
            }
            if !folded { content() }
        }
    }
}

extension RailSection where Accessory == EmptyView {
    init(title: String, id: String, rule: Bool = true, foldedByDefault: Bool = false,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, id: id, rule: rule, foldedByDefault: foldedByDefault,
                  accessory: { EmptyView() }, content: content)
    }
}

/// A section's reading at the right of its header: what is chosen, in the column's dim type
/// (`FilmSizeSection`'s readout).
struct RailReadout: View {
    let text: String
    var body: some View {
        Text(text)
            .font(Theme.Font.ui(12, .medium))
            .foregroundStyle(Theme.dim)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}
