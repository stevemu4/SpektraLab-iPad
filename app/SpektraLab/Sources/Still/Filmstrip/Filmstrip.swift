//  Filmstrip.swift — 1.x's filmstrip under the picture, for both platforms.
//
//  1.x always had one (`Panels/Filmstrip.swift` there: one lazy row, the open frame framed in white, the folder's
//  order); 2.x replaced it with a browser panel beside the picture on the Mac and with nothing but ‹ › on the iPad.
//  A roll is worked through in order — the same film on frame after frame, a look pasted down the strip — so Still
//  puts the strip back.
//
//  - **The rows are the library's** (`MacLibraryData.images`, the query the library and ‹ › already use), so the strip
//    shows what the library shows, in its order, and loads more as it nears its end (`loadMore`).
//  - **A cell is the library's own thumbnail** (`MacBrowserThumbnail`: the develop where there is one, the file's
//    preview where there is not). Nothing here develops anything.
//  - **A tap opens the frame on the same page** (the host's `open`, which is `MacDevelopOpening.open` → the page's
//    `switchFrame`), so the rail keeps its part, its folds and its scroll.
//  - **Paste Settings** is a cell's menu (long press; right click on the Mac), where something is copied.
//
//  Ratings and the pick filters of `main_v1`'s PR #83 are the next step; the strip is drawn so they fit under a cell.

import SwiftUI

struct Filmstrip: View {
    let images: [MacImage]
    /// The open frame: framed, and scrolled into view as it changes.
    let current: LibraryFrame.ID
    let open: (MacImage) -> Void
    /// Paste the copied settings onto a cell's picture; nil where nothing is copied.
    var paste: ((MacImage) -> Void)? = nil
    /// Told as the strip shows one of its last cells.
    var nearEnd: () -> Void = {}
    @Environment(\.railDensity) private var density

    /// A cell's picture box: 3:2, the strip's height less its padding.
    private var box: CGSize {
        let h: CGFloat = density == .touch ? 50 : 44
        return CGSize(width: h * 1.5, height: h)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(Array(images.enumerated()), id: \.element.id) { index, image in
                        cell(image)
                            .id(image.id)
                            .onAppear { if index >= images.count - 4 { nearEnd() } }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .onAppear { reveal(proxy, animated: false) }
            .onChange(of: current) { _, _ in reveal(proxy, animated: true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Filmstrip"))
        .accessibilityIdentifier("still.filmstrip")
    }

    private func isCurrent(_ image: MacImage) -> Bool { image.develop?.frameID == current }

    private func reveal(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let row = images.first(where: isCurrent) else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(row.id, anchor: .center) }
        } else {
            proxy.scrollTo(row.id, anchor: .center)
        }
    }

    private func cell(_ image: MacImage) -> some View {
        let open = isCurrent(image)
        return Button {
            guard !open else { return }
            self.open(image)
        } label: {
            MacBrowserThumbnail(image: image, picture: box)
                .frame(width: box.width, height: box.height)
                .background(Theme.pictureBackground)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(open ? Theme.selectionFrame : Color.clear, lineWidth: 2)
                        .padding(-3)
                }
                .padding(3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let paste, !open {
                Button { paste(image) } label: { Label(L("Paste Settings"), systemImage: "doc.on.clipboard") }
            }
        }
        .accessibilityLabel(image.fileName)
        .accessibilityAddTraits(open ? .isSelected : [])
    }
}

/// The filmstrip with the library it shows: what a host places under its picture. It reads the library's store and
/// its clipboard, and opens a cell through the host (the page's own switch of frame).
struct FilmstripHost: View {
    let frameID: LibraryFrame.ID
    let open: (LibraryFrame.ID) -> Void
    @Environment(AppServices.self) private var model

    var body: some View {
        let store = MacLibraryUI.store(model)
        Filmstrip(
            images: store.images,
            current: frameID,
            open: { row in MacDevelopOpening.open(row, store: store) { open($0) } },
            paste: model.library.clipboard == nil ? nil : { row in
                MacLibraryActions.shared.pasteSettings(onto: [row], store: store, model: model)
            },
            nearEnd: {
                guard store.hasMore else { return }
                Task { await store.loadMore() }
            }
        )
    }
}
