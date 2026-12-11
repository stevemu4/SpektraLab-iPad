#if os(iOS) && !targetEnvironment(macCatalyst)
//  PadSwipeSelect.swift — choosing a run of pictures with one finger, as Photos does (the owner, 2026-12-11:
//  "选择照片的时候不可以滑动多选吗？得加上这个功能，不能手动一个一个点" — to export or to remove them).
//
//  Only in the contact sheet's Select mode (`PadLibraryContactSheet`, `selecting`); outside it the recogniser is
//  off and the sheet scrolls and opens pictures exactly as before.
//
//  - **Sideways starts a choice, up or down scrolls.** The pan fails as soon as the finger has gone further down
//    than across (`PadSwipePan`), and the sheet's scroll view waits for that failure, so a vertical flick is the
//    scroll's from its first point and a sideways one never moves the sheet.
//  - **A run in reading order, not a rectangle.** From the picture the finger landed on to the one under it now,
//    row by row, as Photos does. Going back shrinks the run; nothing outside it is touched.
//  - **The first picture decides.** Landing on one not chosen chooses the run; landing on a chosen one lets the run
//    go. What was chosen before the swipe and lies outside the run stays as it was.
//  - **Which picture is under the finger is arithmetic, not hit-testing** (`PadSheetGeometry`), as the Mac's marquee
//    reads `MacGridLayout`: the sheet's columns, gaps and cell height are the ones it lays out with
//    (`PadSheetMetrics`). A gap counts as its nearer picture, past the last row as the last picture, so the run never
//    flickers while the finger crosses between cells.
//  - **Near the top or bottom edge the sheet scrolls by itself** (a display link moves the scroll view's offset,
//    faster the deeper the finger is in the edge band), and the run follows the pictures as they pass under the
//    finger — a long roll is chosen in one stroke.
//
//  The operating system 17 has no `UIGestureRecognizerRepresentable`: there the sheet is as before (tap to choose).

import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The contact sheet's measures, shared by its layout and the swipe's arithmetic so they cannot drift apart.
enum PadSheetMetrics {
    /// Space between columns.
    static let columnGap: CGFloat = 14
    /// Space between rows.
    static let rowGap: CGFloat = 18
    /// The narrowest a cell is laid out (columns are as many as fit).
    static let minCell: CGFloat = 164
    /// A tile's picture box is this much as tall as it is wide.
    static let pictureRatio: CGFloat = 0.80
    /// Between the picture and the caption line under it.
    static let captionGap: CGFloat = 6
    /// The caption line (film, rating, label — or an empty line of the same height).
    static let captionHeight: CGFloat = 16

    /// A whole cell's height for a tile `side` wide: picture, gap, caption.
    static func cellHeight(side: CGFloat) -> CGFloat { side * pictureRatio + captionGap + captionHeight }
}

/// The sheet's grid as the swipe reads it, in the grid's own points (inside its padding).
struct PadSheetGeometry: Equatable {
    var width: CGFloat
    var columns: Int
    var cellHeight: CGFloat
    var columnGap: CGFloat = PadSheetMetrics.columnGap
    var rowGap: CGFloat = PadSheetMetrics.rowGap

    /// The picture under `point`, among `count`: a gap is its nearer picture, outside the grid the nearest one.
    func index(at point: CGPoint, count: Int) -> Int? {
        guard count > 0, columns > 0, width > 0 else { return nil }
        // `GridItem(.flexible())` columns share the width left after the gaps equally.
        let columnWidth = (width - CGFloat(columns - 1) * columnGap) / CGFloat(columns)
        let column = Int(((point.x + columnGap / 2) / (columnWidth + columnGap)).rounded(.down))
        let row = Int(((point.y + rowGap / 2) / (cellHeight + rowGap)).rounded(.down))
        let i = max(0, row) * columns + min(columns - 1, max(0, column))
        return min(count - 1, i)
    }
}

/// A one-finger pan that gives way at once to a vertical move, and that the scroll view's pan waits for.
final class PadSwipePan: UIPanGestureRecognizer {
    private var origin: CGPoint?
    /// How far a finger may go down before the pan decides it is a scroll (under the pan's own ~10 pt start).
    private let verticalSlop: CGFloat = 6

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if origin == nil { origin = touches.first?.location(in: view) }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, let origin, let now = touches.first?.location(in: view) {
            let across = abs(now.x - origin.x), down = abs(now.y - origin.y)
            if down > verticalSlop, down > across {
                state = .failed
                return
            }
        }
        super.touchesMoved(touches, with: event)
    }

    override func reset() {
        super.reset()
        origin = nil
    }

    /// The scroll view's pan starts only once this one has failed: a sideways stroke never scrolls the sheet.
    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
        if other is UIPanGestureRecognizer, other.view is UIScrollView { return true }
        return super.shouldBeRequiredToFail(by: other)
    }
}

/// The swipe's state: where it began, what was chosen then, and the edge scroll.
@MainActor
final class PadSwipeSelection: NSObject {
    var geometry = PadSheetGeometry(width: 0, columns: 1, cellHeight: 1)
    var rows: [MacImage] = []
    var browser: MacLibraryBrowser?

    private var start: Int?
    private var last: Int?
    private var base: Set<MacImage.ID> = []
    private var choosing = true
    /// The finger, in the grid's own points; moved by the edge scroll between touch events.
    private var point: CGPoint = .zero

    private weak var scrollView: UIScrollView?
    private var edgeSpeed: CGFloat = 0
    private var link: CADisplayLink?
    /// The band at the top and the bottom of the sheet's visible part where it scrolls by itself.
    private let edgeBand: CGFloat = 72
    /// Points a second, with the finger at the very edge.
    private let edgeTopSpeed: CGFloat = 1100

    func begin(at now: CGPoint, from first: CGPoint, recognizer: UIGestureRecognizer) {
        guard let browser, let i = geometry.index(at: first, count: rows.count) else { return }
        start = i
        last = nil
        base = browser.selection
        choosing = !base.contains(rows[i].id)
        point = now
        scrollView = Self.scrollView(under: recognizer)
        apply()
        follow(recognizer)
    }

    func move(to now: CGPoint, recognizer: UIGestureRecognizer) {
        guard start != nil else { return }
        point = now
        apply()
        follow(recognizer)
    }

    func end() {
        start = nil
        last = nil
        base = []
        stopEdge()
        scrollView = nil
    }

    /// The run from the first picture to the one under the finger, chosen or let go over what was chosen before.
    private func apply() {
        guard let s = start, s < rows.count, let browser,
              let j = geometry.index(at: point, count: rows.count), j != last else { return }
        last = j
        let run = Set(rows[min(s, j)...max(s, j)].map(\.id))
        browser.selection = choosing ? base.union(run) : base.subtracting(run)
        browser.anchor = rows[s].id
        browser.focus = rows[j].id
    }

    // MARK: the edge scroll

    private func follow(_ recognizer: UIGestureRecognizer) {
        guard let scrollView else { return }
        let y = recognizer.location(in: scrollView).y - scrollView.bounds.minY
        let top = scrollView.adjustedContentInset.top
        let bottom = scrollView.bounds.height - scrollView.adjustedContentInset.bottom
        if y < top + edgeBand {
            edgeSpeed = -edgeTopSpeed * min(1, (top + edgeBand - y) / edgeBand)
        } else if y > bottom - edgeBand {
            edgeSpeed = edgeTopSpeed * min(1, (y - (bottom - edgeBand)) / edgeBand)
        } else {
            edgeSpeed = 0
        }
        if edgeSpeed == 0 { stopEdge() } else { startEdge() }
    }

    private func startEdge() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopEdge() {
        link?.invalidate()
        link = nil
        edgeSpeed = 0
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard start != nil, let scrollView, edgeSpeed != 0 else { stopEdge(); return }
        let step = edgeSpeed * CGFloat(max(0, link.targetTimestamp - link.timestamp))
        let minY = -scrollView.adjustedContentInset.top
        let maxY = max(minY, scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height)
        let old = scrollView.contentOffset.y
        let new = min(maxY, max(minY, old + step))
        guard new != old else { return }
        scrollView.contentOffset.y = new
        // The finger has not moved on the glass, so it is over pictures `new - old` further along the grid.
        point.y += new - old
        apply()
    }

    /// The vertical scroll view the swipe began in: the first one up from the view under the finger.
    private static func scrollView(under recognizer: UIGestureRecognizer) -> UIScrollView? {
        guard let host = recognizer.view else { return nil }
        var view = host.hitTest(recognizer.location(in: host), with: nil)
        while let v = view {
            if let s = v as? UIScrollView, s.isScrollEnabled, s.contentSize.width <= s.bounds.width + 1 { return s }
            view = v.superview
        }
        return nil
    }
}

@available(iOS 18.0, *)
struct PadSwipeSelectRecognizer: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let geometry: PadSheetGeometry
    let rows: [MacImage]
    let browser: MacLibraryBrowser

    func makeCoordinator(converter: CoordinateSpaceConverter) -> PadSwipeSelection { PadSwipeSelection() }

    func makeUIGestureRecognizer(context: Context) -> PadSwipePan {
        let pan = PadSwipePan()
        pan.maximumNumberOfTouches = 1
        pan.isEnabled = enabled
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: PadSwipePan, context: Context) {
        let swipe = context.coordinator
        swipe.geometry = geometry
        swipe.rows = rows
        swipe.browser = browser
        if recognizer.isEnabled != enabled {
            // Turning it off mid-stroke cancels the stroke (the action sees `.cancelled`).
            recognizer.isEnabled = enabled
            if !enabled { swipe.end() }
        }
    }

    func handleUIGestureRecognizerAction(_ recognizer: PadSwipePan, context: Context) {
        // The recogniser's view is the hosting view; the converter's points are the grid's own (`CoexistingDrag`).
        let now = context.converter.localLocation
        let swipe = context.coordinator
        switch recognizer.state {
        case .began:
            let moved = recognizer.translation(in: recognizer.view)
            swipe.begin(at: now, from: CGPoint(x: now.x - moved.x, y: now.y - moved.y), recognizer: recognizer)
        case .changed:
            swipe.move(to: now, recognizer: recognizer)
        default:
            swipe.end()
        }
    }
}

extension View {
    /// Swipe to choose a run of the sheet's pictures, while `enabled` (Select mode). Nothing on the operating system 17.
    @ViewBuilder
    func padSwipeSelect(enabled: Bool, geometry: PadSheetGeometry, rows: [MacImage], browser: MacLibraryBrowser) -> some View {
        if #available(iOS 18.0, *) {
            gesture(PadSwipeSelectRecognizer(enabled: enabled, geometry: geometry, rows: rows, browser: browser))
        } else {
            self
        }
    }
}
#endif
