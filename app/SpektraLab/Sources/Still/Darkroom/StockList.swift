//  StockList.swift — the film and the paper as 1.x listed them: names, grouped, every one in sight.
//
//  1.x v4's left rail (2026-09-26) chose a film and a paper from two lists of names: the whole catalogue on one
//  screen, the chosen one marked, a tap developing it on the canvas — the canvas is the preview. 2.x replaced the
//  lists with grids of rendered cards (`StockGridPanel`, 2026-11-16), which show a handful at a time and develop
//  each card they show. Still keeps the cards for browsing (the grid is still reachable where it was) and makes
//  the list the rail's own, because the owner's way of working is to run down the names and watch the picture.
//
//  **What a tap does is the card's** (`StockCardButton.pick`): the same `StockPreviewRules.pick`, the same
//  `session.change`, so Undo, the history and Copy Settings see a list's pick exactly as a card's. A film tapped
//  with film emulation off turns it back on, as the touch tray's cards do (`activateFilmOnPick`).
//
//  **Nothing here asks the engine for anything.** No card is shown, so no card is rendered: a list costs what its
//  text costs, and the only develop a tap starts is the frame's own.
//
//  Groups: the strips' own shelves (`StockShelf`), each stock on exactly one beside All and Favourites, in the
//  strips' order (maker, then name). Favourites, when there are any, head the list as well as standing in their
//  own group; a star is put on or taken off from a row's menu (long press, or a right click on the Mac).

import SwiftUI

struct StockList: View {
    let session: OpenFrameSession
    let frame: LibraryFrame
    let material: StockPreviewCard.Strip
    /// Told after a row's pick has been written: the host clears a held original, notes a recent stock.
    var picked: (StockPreviewCard) -> Void = { _ in }
    /// The list's own height in a rail, where it scrolls inside it: the catalogue is 29 films, and drawn whole the
    /// film list alone was two screens of an iPad mini, with Film Exposure and the papers under it (review of
    /// `ad21d42`). Nil: drawn whole.
    var maxHeight: CGFloat? = nil
    @Environment(\.railDensity) private var density

    private var catalog: StockCatalog { .shared }
    private var params: FilmParams { session.edit.params }
    private var applies: Bool { session.edit.appliesFilm }

    /// One run of rows under a title; an empty title is the list's head (No Film, No Paper, the DI).
    private struct StockGroup: Identifiable {
        let id: String
        let title: String
        let cards: [StockPreviewCard]
    }

    var body: some View {
        // A star put on or taken off anywhere moves this, so the list is drawn again with it.
        let _ = StockPersonal.shared.revision
        Group {
            if let maxHeight {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) { rows }
                        .frame(height: maxHeight)
                        .scrollIndicators(.visible)
                        // The chosen row in sight when the list appears and when another frame comes, and never on a
                        // tap: a row the finger can see is not moved from under it (`StockPreviewRules.reveal`'s rule).
                        .onAppear { reveal(proxy) }
                        .onChange(of: frame.id) { _, _ in reveal(proxy) }
                }
            } else {
                rows
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("still.stockList." + material.rawValue)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if material == .film && !frame.isComposite { noFilmRow.id(Self.noFilmRowID) }
            ForEach(groups) { group in
                if !group.title.isEmpty { groupTitle(group.title) }
                ForEach(group.cards, id: \.id) { card in
                    row(card, in: group.id)
                        .id(Self.rowID(card, in: group.id))
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: scrolling to the chosen row

    private static let noFilmRowID = "noFilm"

    /// A row's place: the stock's own id in its shelf; a favourite's copy at the head is told apart, so the list
    /// scrolls to the stock among its kind.
    private static func rowID(_ card: StockPreviewCard, in group: String) -> String {
        group.hasSuffix(".favourites") ? "favourite." + card.stock : card.stock
    }

    private var chosenRowID: String? {
        guard applies else { return material == .film ? Self.noFilmRowID : nil }
        switch material {
        case .film: return params.filmStock
        case .paper:
            let paper = StockPreviewRules.chosenPaper(params, catalog)
            return paper.isEmpty ? nil : paper
        }
    }

    private func reveal(_ proxy: ScrollViewProxy) {
        guard let id = chosenRowID else { return }
        // After the rows are laid out: on the first pass the proxy has nothing to scroll to.
        DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
    }

    // MARK: the groups

    private var groups: [StockGroup] {
        switch material {
        case .film: filmGroups
        case .paper: paperGroups
        }
    }

    private var filmGroups: [StockGroup] {
        let all = StockPreviewRules.filmStrip(catalog)
        var out: [StockGroup] = []
        let starred = StockShelf.favourites.cards(all, catalog)
        if !starred.isEmpty { out.append(StockGroup(id: "film.favourites", title: StockShelf.favourites.title, cards: starred)) }
        for shelf in [StockShelf.negative, .positive, .cine, .mono] {
            let cards = shelf.cards(all, catalog)
            if !cards.isEmpty { out.append(StockGroup(id: "film." + shelf.rawValue, title: shelf.title, cards: cards)) }
        }
        return out
    }

    /// Every paper, always, so the list never changes its length (the strips' rule, `paperShelf`): those this
    /// film cannot print on are greyed. No Paper and the Digital Intermediate lead, under no title.
    private var paperGroups: [StockGroup] {
        let film = params.filmStock
        let all = StockPreviewRules.paperShelf(under: film, catalog)
        let head = all.filter { $0.isNoPaper || $0.isDigitalIntermediate }
        let papers = all.filter { !$0.isNoPaper && !$0.isDigitalIntermediate }
        var out: [StockGroup] = [StockGroup(id: "paper.head", title: "", cards: head)]
        let starred = StockShelf.favourites.cards(papers, catalog)
        if !starred.isEmpty { out.append(StockGroup(id: "paper.favourites", title: StockShelf.favourites.title, cards: starred)) }
        for shelf in [StockShelf.standard, .mono] {
            let cards = shelf.cards(papers, catalog)
            if !cards.isEmpty { out.append(StockGroup(id: "paper." + shelf.rawValue, title: shelf.title, cards: cards)) }
        }
        return out
    }

    // MARK: what a row is

    /// The papers this frame's film can be printed on (or scanned: No Paper is always one). A film is always live.
    private var livePapers: Set<String> {
        Set(StockPreviewRules.paperStrip(under: params.filmStock, catalog).map(\.id))
    }

    private func isLive(_ card: StockPreviewCard) -> Bool {
        switch card.strip {
        case .film: true
        case .paper: applies && livePapers.contains(card.id)
        }
    }

    private func isChosen(_ card: StockPreviewCard) -> Bool {
        guard applies else { return false }
        switch card.strip {
        case .film: return card.stock == params.filmStock
        case .paper: return card.stock == StockPreviewRules.chosenPaper(params, catalog)
        }
    }

    private func name(_ card: StockPreviewCard) -> String {
        if let stock = catalog.stock(card.stock) { return stock.name }
        return card.shownName
    }

    // MARK: drawing

    private func groupTitle(_ title: String) -> some View {
        Text(title)
            .font(density.groupFont)
            .foregroundStyle(Theme.dim)
            .textCase(nil)
            .frame(maxWidth: .infinity, minHeight: density.groupHeight, alignment: .bottomLeading)
            .padding(.horizontal, 16)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private var noFilmRow: some View {
        let chosen = !applies
        return Button {
            guard !chosen else { return }
            session.change { $0.setAppliesFilm(false) }
        } label: {
            rowFace(title: L("No Film"), swatch: nil, chosen: chosen, live: true, starred: false, paired: nil)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("still.stockList.noFilm")
    }

    private func row(_ card: StockPreviewCard, in group: String) -> some View {
        let live = isLive(card)
        let chosen = isChosen(card)
        let starred = card.canBeStarred(catalog) && catalog.isFavourite(card.stock)
        let stock = catalog.stock(card.stock)
        // A paper made for this film says so with the film's own colour, as the paper cards do.
        let paired: Color? = card.strip == .paper && catalog.isRecommendedPairing(film: card.film, paper: card.stock)
            ? catalog.stock(card.film)?.color : nil
        return Button { pick(card) } label: {
            rowFace(title: name(card), swatch: stock?.color, chosen: chosen, live: live, starred: starred, paired: paired)
        }
        .buttonStyle(.plain)
        // A paper this film cannot use, or any paper with film emulation off, cannot be chosen. A film can: it turns
        // emulation back on.
        .disabled(!live && card.strip == .paper)
        .contextMenu {
            if card.canBeStarred(catalog) {
                Button {
                    catalog.setFavourite(card.stock, !starred)
                } label: {
                    Label(starred ? L("Unfavourite") : L("Favourite"), systemImage: starred ? "star.slash" : "star")
                }
            }
        }
        .accessibilityLabel(name(card) + (starred ? L(", favourite") : ""))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("still.stockList.\(group).\(card.stock)")
    }

    private func rowFace(title: String, swatch: Color?, chosen: Bool, live: Bool, starred: Bool, paired: Color?) -> some View {
        HStack(spacing: 10) {
            // The stock's own colour, the swatch its card and its film edge wear; none for No Film and No Paper.
            Circle()
                .fill(swatch ?? Color.clear)
                .overlay { if swatch == nil { Circle().strokeBorder(Theme.dim, lineWidth: 1) } }
                .frame(width: 8, height: 8)
            Text(title)
                .font(density.rowFont(selected: chosen))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if let paired {
                Circle().fill(paired).frame(width: 5, height: 5).accessibilityHidden(true)
            }
            Spacer(minLength: 6)
            if starred {
                Image(systemName: "star.fill")
                    .font(.system(size: density == .touch ? 12 : 9, weight: .semibold))
                    .foregroundStyle(chosen ? Theme.onSelection : Theme.dim)
                    .accessibilityHidden(true)
            }
            if chosen {
                Image(systemName: "checkmark")
                    .font(.system(size: density == .touch ? 14 : 11, weight: .bold))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(chosen ? Theme.onSelection : Theme.text)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: density.rowHeight, alignment: .leading)
        .background {
            if chosen {
                RoundedRectangle(cornerRadius: density == .touch ? 10 : 6, style: .continuous).fill(Theme.selection)
            }
        }
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .opacity(live ? 1 : Theme.disabledOpacity)
    }

    // MARK: the pick, as a card makes it

    private func pick(_ card: StockPreviewCard) {
        let activate = card.strip == .film && !applies
        guard activate || isLive(card) else { return }
        let choice = StockPreviewRules.pick(card, film: params.filmStock, paper: StockPreviewRules.chosenPaper(params, catalog))
        guard activate || choice != nil else { return }
        session.change { edit in
            if activate { edit.setAppliesFilm(true) }
            switch choice {
            case .film(let film): edit.params.load(film: film)
            case .paper(let paper): edit.params.print(on: paper)
            case .digitalIntermediate: edit.params.scanFilm = false; edit.params.digitalIntermediate = true
            case .noPaper: edit.params.scanFilm = true; edit.params.digitalIntermediate = false
            case nil: break
            }
        }
        picked(card)
    }
}
