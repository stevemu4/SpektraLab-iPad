import XCTest

@MainActor
final class PadSmokeUITests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.spektralab.mac.local")
    func start() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["--language", "zh-Hans", "-ui.appearance", "system"]
        app.launch()
        XCTAssertTrue(el("mac.library.import").waitForExistence(timeout: 40), app.debugDescription)
    }
    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    func named(_ query: XCUIElementQuery, _ names: [String]) -> XCUIElement {
        query.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", names, names)).firstMatch
    }
    func tap(_ e: XCUIElement) {
        XCTAssertTrue(e.waitForExistence(timeout: 12), app.debugDescription)
        e.tap()
    }
    func reveal(_ item: XCUIElement) {
        let form = app.collectionViews.firstMatch
        for _ in 0..<4 {
            if item.exists && item.isHittable { return }
            form.swipeUp()
        }
        XCTAssertTrue(item.exists, app.debugDescription)
    }
    func wait(_ seconds: Double = 0.6) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
    func shot(_ name: String) {
        wait()
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    var cells: XCUIElementQuery { app.buttons.matching(identifier: "mac.library.cell") }
    func photos() {
        tap(el("mac.library.import")); tap(el("pad.library.import.photos"))
        let photos = app.images.matching(identifier: "PXGGridLayout-Info")
        XCTAssertTrue(photos.element(boundBy: 2).waitForExistence(timeout: 20), app.debugDescription)
        for i in 0..<3 { tap(photos.element(boundBy: i)) }
        tap(named(app.navigationBars.buttons, ["完成", "Done", "Add", "添加"]))
    }
    func testEditedCollectionSurvivesBothFilterResets() {
        start()
        let title = el("pad.library.sources")
        tap(title)
        let edited = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "已修改照片")).firstMatch
        tap(edited)
        XCTAssertTrue(title.label.contains("已修改照片"))

        tap(named(app.buttons, ["搜索"]))
        let field = app.textFields.firstMatch
        func searchForMissingPhoto() {
            tap(field)
            field.typeText("StillMissingFixture0000\n")
            XCTAssertTrue(app.staticTexts["没有符合过滤器的图像。"].waitForExistence(timeout: 10))
        }
        searchForMissingPhoto()
        tap(app.buttons["清除过滤器"])
        XCTAssertTrue(title.label.contains("已修改照片"))
        searchForMissingPhoto()
        tap(named(app.buttons, ["更多"]))
        tap(named(app.buttons, ["过滤器"]))
        tap(app.collectionViews.buttons["清除过滤器"].firstMatch)
        tap(app.navigationBars.buttons["完成"])
        XCTAssertTrue(title.label.contains("已修改照片"))
        XCTAssertFalse(app.staticTexts["没有符合过滤器的图像。"].exists)
    }

    func test1Photos() {
        start()
        let previous = Set(cells.allElementsBoundByIndex.map(\.label))
        let n = cells.count
        photos()
        XCTAssertTrue(cells.element(boundBy: n + 2).waitForExistence(timeout: 45), app.debugDescription)
        XCTAssertEqual(cells.count, n + 3, app.debugDescription)
        XCTAssertFalse(el("mac.import.go").exists)
        shot("direct-photos-import")
        guard let imported = cells.allElementsBoundByIndex.first(where: { !previous.contains($0.label) }) else {
            return XCTFail("No new fixture photo in the library")
        }
        imported.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        let none = el("still.stockList.noFilm")
        XCTAssertTrue(none.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(none.isSelected)
        let paperRow = el("still.stockList.paper").buttons.firstMatch
        XCTAssertTrue(paperRow.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(paperRow.isEnabled)
        tap(el("ipad.editor.back"))
    }

    func test2Export() {
        start()
        tap(el("pad.library.select"))
        tap(cells.element(boundBy: 0))
        tap(el("pad.library.export"))
        XCTAssertTrue(el("ipad.export.run").waitForExistence(timeout: 40),app.debugDescription)
        let slider = app.sliders["ipad.export.quality"]
        let value = el("ipad.export.qualityValue")
        XCTAssertTrue(slider.exists && value.exists, app.debugDescription)
        XCTAssertLessThan(abs(slider.frame.midY - value.frame.midY), 5)
        XCTAssertLessThanOrEqual(slider.frame.maxX, value.frame.minX)
        shot("export-single")
        let toggle = el("ipad.export.photos")
        XCTAssertTrue(toggle.exists)
        if toggle.value as? String != "1" { tap(toggle) }
        tap(el("ipad.export.run"))
        XCTAssertTrue(el("ipad.export.done").waitForExistence(timeout: 100), app.debugDescription)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "照片", "1")).firstMatch.exists, app.debugDescription)
        tap(el("ipad.export.done"))
    }

    func test2bBatch() {
        start()
        tap(el("pad.library.select"))
        for i in 0..<3 {
            let cell = cells.element(boundBy: i)
            if !cell.isSelected { tap(cell) }
        }
        tap(el("pad.library.export"))
        XCTAssertTrue(el("ipad.export.run").waitForExistence(timeout: 40),app.debugDescription)
        shot("export-multiple")
        tap(named(app.buttons, ["下一张照片"]))
        let size = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "尺寸")).firstMatch
        tap(size)
        XCTAssertTrue(app.navigationBars["尺寸"].waitForExistence(timeout: 8), app.debugDescription)

    }
    func folder(_ name: String) {
        tap(el("mac.library.import")); tap(el("pad.library.import.files"))
        let onDevice = named(app.descendants(matching: .any), ["On My iPad", "我的 iPad", "我的iPad", "在我的 iPad 上"])
        _ = onDevice.waitForExistence(timeout: 8)
        if onDevice.exists && onDevice.isHittable { onDevice.tap() }
        let target = app.collectionViews["File View"].cells.matching(
            NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ",")
        ).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 10), app.debugDescription)
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        let open = named(app.buttons, ["Open", "打开", "開啟", "Choose", "选取"])
        tap(open)
        XCTAssertTrue(el("mac.import.go").waitForExistence(timeout: 15),app.debugDescription)
        XCTAssertTrue(el("mac.import.go").wait(for: \.isEnabled, toEqual: true, timeout: 120),app.debugDescription)
    }
    func test3Files() {
        start(); folder("Field Notes"); shot("import-files")
        tap(el("pad.import.options"))
        XCTAssertTrue(app.switches.matching(NSPredicate(format: "label CONTAINS %@", "子文件夹")).firstMatch.exists, app.debugDescription)
        let copy = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "拷贝到文件夹")).firstMatch
        reveal(copy)
    }
    func test4Large() {
        start()
        XCTAssertEqual(UIApplication.shared.preferredContentSizeCategory, .extraExtraLarge)
        folder("Field Notes")
        shot("import-large")
    }

    func test5Stop() {
        start()
        folder("Long Roll")
        let go = el("mac.import.go")
        XCTAssertEqual(Int(go.label.filter(\.isNumber)), 3201, go.label)
        go.tap()
        let stop = el("pad.import.stop")
        // XCTest's existence waiter polls once a second. Hit the first visible Stop between chunks.
        let deadline = Date().addingTimeInterval(10)
        while !stop.exists && Date() < deadline { wait(0.05) }
        XCTAssertTrue(stop.exists, app.debugDescription)
        stop.tap()
        XCTAssertTrue(el("mac.library.import").waitForExistence(timeout: 120), app.debugDescription)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "mac.library.cell", "Roll-")).firstMatch.waitForExistence(timeout: 30), app.debugDescription)
        tap(el("mac.library.import"))
        XCTAssertTrue(el("pad.library.import.files").isHittable)
    }
    func test6Progress() {
        start()
        tap(el("pad.library.select"))
        // A dozen catalog originals make a visible batch while staying below the exporter's frame limit.
        for index in 0..<12 { cells.element(boundBy: index).tap() }
        tap(el("pad.library.export"))
        let run = el("ipad.export.run")
        XCTAssertTrue(run.waitForExistence(timeout: 90), app.debugDescription)
        XCTAssertTrue(run.isEnabled, app.debugDescription)
        XCTAssertEqual(Int(run.label.filter(\.isNumber)), 12, run.label)
        run.tap()
        let stop = el("ipad.export.stop")
        XCTAssertTrue(stop.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.progressIndicators.firstMatch.exists, app.debugDescription)
        let progress = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        progress.name = "export-progress"
        progress.lifetime = .keepAlways
        add(progress)
        stop.tap()
        XCTAssertTrue(run.waitForExistence(timeout: 60), app.debugDescription)
    }

    private func allPhotos() {
        start()
        tap(el("pad.library.sources"))
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "全部照片")).firstMatch)
        if el("pad.library.select").label == "完成" { tap(el("pad.library.select")) }
    }

    private func revealInRail(_ item: XCUIElement, in listID: String? = nil, up: Bool = true) {
        let rail = app.scrollViews["still.darkroomRail"]
        func scroll(_ container: XCUIElement, up: Bool) {
            if up { container.swipeUp() } else { container.swipeDown() }
        }
        if let listID {
            let list = el(listID)
            for _ in 0..<8 {
                if item.exists && item.isHittable { return }
                if list.exists {
                    let midY = list.frame.midY
                    if midY >= rail.frame.minY + 40 && midY <= rail.frame.maxY - 40 { break }
                    scroll(rail, up: midY > rail.frame.maxY - 40)
                } else {
                    scroll(rail, up: up)
                }
            }
            if list.exists {
                for _ in 0..<8 {
                    if item.exists && item.isHittable { return }
                    scroll(list, up: up)
                }
                for _ in 0..<10 {
                    if item.exists && item.isHittable { return }
                    scroll(list, up: !up)
                }
            }
        }
        for _ in 0..<32 {
            if item.exists && item.isHittable { return }
            let towardsEnd = item.exists ? item.frame.midY > rail.frame.midY : up
            // Drag in the margin so a nested stock list or slider cannot consume the gesture.
            let start = rail.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: towardsEnd ? 0.85 : 0.15))
            let end = rail.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: towardsEnd ? 0.15 : 0.85))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(item.exists && item.isHittable, app.debugDescription)
    }

    private func openStocks(_ photo: XCUIElement) {
        XCTAssertTrue(photo.wait(for: \.isHittable, toEqual: true, timeout: 10), app.debugDescription)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        let darkroom = el("ipad.editor.darkroom")
        XCTAssertTrue(darkroom.waitForExistence(timeout: 20), app.debugDescription)
        if !darkroom.isSelected { tap(darkroom) }
        XCTAssertTrue(el("still.darkroomRail").waitForExistence(timeout: 10), app.debugDescription)
    }

    private var photographs: XCUIElementQuery {
        cells.matching(NSPredicate(format: "NOT (label ENDSWITH[c] %@ OR label ENDSWITH[c] %@)", ".spektrapair", ".spektradouble"))
    }

    private func openComposite(suffix: String, menuTitle: String) -> XCUIElement {
        allPhotos()
        let piece = cells.matching(NSPredicate(format: "label ENDSWITH[c] %@", suffix)).firstMatch
        if !piece.exists {
            tap(el("pad.library.select"))
            tap(photographs.element(boundBy: 0))
            tap(photographs.element(boundBy: 1))
            tap(el("pad.library.selectionMore"))
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", menuTitle)).firstMatch)
            XCTAssertTrue(piece.waitForExistence(timeout: 20))
            if el("pad.library.select").label == "完成" { tap(el("pad.library.select")) }
        }
        openStocks(piece)
        return piece
    }

    func testPairExposureKeepsItsTarget() {
        let pair = openComposite(suffix: ".spektrapair", menuTitle: "半格组")
        let exposure = el("still.film.exposure")
        let reset = el("still.film.exposure.reset")
        let field = exposure.textFields.firstMatch
        let targets = el("still.film.exposure.target").buttons
        revealInRail(exposure)
        func pick(_ index: Int) {
            let item = targets.element(boundBy: index)
            tap(item)
            XCTAssertTrue(item.wait(for: \.isSelected, toEqual: true, timeout: 3), "Tapped \(item.label), slider reads \(exposure.label)")
            XCTAssertTrue(exposure.label.contains(item.label), exposure.label)
        }
        XCTAssertEqual(targets.count, 3)
        pick(0)
        let bothEV = field.value as? String
        pick(2)
        let otherEV = field.value as? String
        pick(1)
        if reset.isEnabled { tap(reset) }
        let zero = field.value as? String
        let target = exposure.label
        XCTAssertTrue(target.contains("左格") || target.contains("上格"), target)
        let track = exposure.children(matching: .other).firstMatch
        let centre = track.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        centre.press(forDuration: 0.2, thenDragTo: track.coordinate(withNormalizedOffset: CGVector(dx: 0.73, dy: 0.5)))
        let moved = field.value as? String
        XCTAssertNotNil(moved)
        XCTAssertNotEqual(moved, zero)
        pick(0)
        XCTAssertEqual(field.value as? String, bothEV)
        pick(2)
        XCTAssertEqual(field.value as? String, otherEV)
        XCTAssertNotEqual(exposure.label, target)
        pick(1)
        XCTAssertEqual(exposure.label, target)
        XCTAssertEqual(field.value as? String, moved)
        tap(el("ipad.editor.undo"))
        XCTAssertEqual(field.value as? String, zero)
        tap(el("ipad.editor.redo"))
        XCTAssertEqual(field.value as? String, moved)
        shot("half-frame-exposure")
        XCUIDevice.shared.orientation = .portrait
        pick(2)
        XCTAssertEqual(field.value as? String, otherEV)
        shot("half-frame-exposure-portrait")
        tap(el("ipad.editor.back"))
        tap(el("pad.library.sources"))
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "已修改照片")).firstMatch)
        XCTAssertTrue(pair.waitForExistence(timeout: 10), app.debugDescription)
    }

    func testGreyFilmCardStartsVisiblePreviews() {
        allPhotos()
        openStocks(photographs.firstMatch)
        let none = el("still.stockList.noFilm")
        if !none.isHittable { revealInRail(none, in: "still.stockList.film", up: false) }
        tap(none)
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "stock-preview.film:"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 15))
        let visible = cards.allElementsBoundByIndex.filter { $0.isHittable }.map(\.identifier)
        guard let first = visible.first else { return XCTFail("No visible film cards") }
        let card = el(first)
        for id in visible {
            let item = el(id)
            let settled = NSPredicate(format: "exists == YES AND (value == nil OR value == '')")
            let ready = XCTNSPredicateExpectation(predicate: settled, object: item)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 60), .completed, id)
        }
        XCTAssertTrue(none.isSelected)
        XCTAssertFalse(card.isSelected)
        shot("22-unselected-film")
        tap(card)
        XCTAssertTrue(card.wait(for: \.isSelected, toEqual: true, timeout: 10))
    }

    func testChooseFilmWithoutSwitch() {
        allPhotos()
        let photo = photographs.firstMatch
        openStocks(photo)
        let none = el("still.stockList.noFilm")
        let paper = el("still.stockList.paper").buttons.firstMatch
        let stock = el("still.stockList.film.negative.cinestill_800t")
        // The touch suite may already have edited this frame. Start this round trip at No Film.
        if !none.isHittable { revealInRail(none, in: "still.stockList.film", up: false) }
        tap(none)
        XCTAssertTrue(none.isSelected)
        XCTAssertFalse(paper.isEnabled)
        XCTAssertFalse(el("ipad.editor.emulation").exists)
        if !stock.isHittable { revealInRail(stock, in: "still.stockList.film") }
        tap(stock)
        XCTAssertTrue(stock.isSelected)
        XCTAssertTrue(paper.isEnabled)
        let selectedPaper = el("still.stockList.paper").buttons.matching(NSPredicate(format: "isSelected == YES")).firstMatch
        XCTAssertTrue(selectedPaper.waitForExistence(timeout: 5), app.debugDescription)
        let paperID = selectedPaper.identifier
        let paperLabel = selectedPaper.label
        XCTAssertFalse(paperID.isEmpty, app.debugDescription)
        XCTAssertFalse(paperLabel.isEmpty, app.debugDescription)
        if !none.isHittable { revealInRail(none, in: "still.stockList.film", up: false) }
        tap(none)
        XCTAssertTrue(none.isSelected)
        tap(el("ipad.editor.undo"))
        XCTAssertTrue(stock.isSelected)
        XCTAssertTrue(paper.isEnabled)
        XCTAssertTrue(el(paperID).isSelected, "Expected paper \(paperLabel) (\(paperID)) to stay selected after Undo")
        tap(el("ipad.editor.back"))
        openStocks(photo)
        XCTAssertTrue(stock.isSelected)
        XCTAssertTrue(paper.isEnabled)
        XCTAssertTrue(el(paperID).isSelected, "Expected paper \(paperLabel) (\(paperID)) to stay selected after reopen")
        XCUIDevice.shared.orientation = .portrait
        if !none.isHittable { revealInRail(none, in: "still.stockList.film", up: false) }
        tap(none)
        XCTAssertTrue(none.isSelected)
        XCTAssertFalse(paper.isEnabled)
        XCTAssertTrue(stock.isHittable)
        shot("no-film-portrait")
    }

    func testLibraryPopoverAndEditTools() {
        allPhotos()
        tap(el("pad.library.sources"))
        let views = app.popovers.firstMatch
        XCTAssertTrue(views.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(views.frame.width, 300)
        let all = views.buttons["全部照片"]
        XCTAssertGreaterThanOrEqual(all.frame.height, 48)
        shot("library-views")
        tap(all)
        openStocks(photographs.firstMatch)
        let finish = el("ipad.editor.finish")
        XCTAssertEqual(finish.label, "后期")
        tap(finish)
        let brightness = el("still.finish.tool.brightness")
        let contrast = el("still.finish.tool.contrast")
        XCTAssertTrue(brightness.isHittable && contrast.isHittable)
        if !el("still.finish.slider.brightness").exists { tap(brightness) }
        XCTAssertTrue(el("still.finish.slider.exposure").isHittable)
        if !el("still.finish.slider.contrast").exists { tap(contrast) }
        XCTAssertTrue(el("still.finish.slider.contrast").isHittable)
        shot("edit-landscape")
        XCUIDevice.shared.orientation = .portrait
        if el("still.finish.slider.brightness").exists { tap(brightness) }
        if el("still.finish.slider.contrast").exists { tap(contrast) }
        XCTAssertTrue(brightness.isHittable && contrast.isHittable)
        shot("edit-portrait")
    }

    func testCompositeWhiteBalanceOpensSelectedLayer() {
        for (suffix, title, keys) in [(".spektrapair", "半格组", ["left", "right"]),
                                      (".spektradouble", "多重曝光", ["bottom", "top"])] {
            _ = openComposite(suffix: suffix, menuTitle: title)
            for key in [keys[0], keys[0], keys[1]] {
                let wb = el("layers.wb." + key)
                revealInRail(wb)
                tap(wb)
                XCTAssertTrue(el("ipad.editor.layers").isSelected)
                XCTAssertTrue(el("layers.page." + key).exists)
                XCTAssertTrue(el("layers.page.wb").exists)
                if key == keys[1] { shot("white-balance-layer-" + key) }
                tap(el("ipad.editor.darkroom"))
            }
            tap(el("ipad.editor.back"))
        }
    }

    func testTouchMaskToolsAndHistogramBounds() {
        allPhotos()
        openStocks(photographs.firstMatch)
        XCTAssertTrue(el("still.stockList.film").exists, app.debugDescription)
        tap(el("ipad.editor.layers"))
        for key in ["brush", "linear", "radial", "eraser"] {
            let item = el("layers.tool." + key)
            XCTAssertTrue(item.isHittable, item.debugDescription)
            XCTAssertGreaterThanOrEqual(item.frame.width, 44)
            XCTAssertGreaterThanOrEqual(item.frame.height, 44)
        }
        tap(el("layers.tool.brush"))
        XCTAssertTrue(el("layers.tool.pill").isHittable)
        let pill = el("layers.tool.pill")
        for tool in ["radial", "linear"] {
            tap(el("layers.tool." + tool))
            XCTAssertFalse(pill.exists)
        }
        let canvas = el("ipad.editor.canvas")
        let begin = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45))
        begin.press(forDuration: 0.2, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.58)))
        for (join, tool) in [("减去", "线性渐变"), ("相交", "径向渐变")] {
            tap(el("layers.combine"))
            let menu = app.popovers.firstMatch
            tap(menu.buttons[join])
            tap(menu.buttons[tool])
            XCTAssertTrue(pill.waitForExistence(timeout: 3), "Missing \(join) · \(tool)")
            XCTAssertTrue(pill.label.contains(join) && pill.label.contains(tool), pill.label)
        }
        shot("mask-tools-landscape")
        let card = el("ipad.editor.histogram.card")
        if !card.exists {
            let hist = el("ipad.editor.histogram")
            XCTAssertTrue(hist.waitForExistence(timeout: 12), app.debugDescription)
            hist.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(card.waitForExistence(timeout: 8))
            let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            start.press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.94)))
            XCTAssertTrue(canvas.frame.insetBy(dx: -1, dy: -1).contains(card.frame), "card \(card.frame), canvas \(canvas.frame)")
            XCTAssertTrue(el("ipad.editor.histogram.close").isHittable)
        }
        shot("histogram-in-canvas")
    }

    func testInlineCropInDarkroomAndFinish() {
        allPhotos()
        openStocks(photographs.firstMatch)

        let cropOpen = el("still.crop.open")
        revealInRail(cropOpen)
        tap(cropOpen)

        let cancel = el("ipad.crop.cancel")
        let done = el("crop.done")
        let rotate = el("crop.rotate")
        let flip = el("crop.flip")
        XCTAssertTrue(cancel.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(done.isHittable && rotate.isHittable && flip.isHittable, app.debugDescription)
        XCTAssertGreaterThan(cancel.frame.minX, app.frame.midX, "Inline crop controls should sit in the right rail: \(cancel.frame) vs \(app.frame)")
        XCTAssertGreaterThan(done.frame.minX, cancel.frame.minX, "Done should sit to the right of Cancel")
        XCTAssertFalse(el("ipad.editor.back").isHittable, "Editor top bar should stand aside while inline crop is open")
        XCTAssertTrue(app.staticTexts["裁剪"].exists, app.debugDescription)
        shot("inline-crop-darkroom")

        // Every tool is out in the rail (no More menu in the inline crop): each fully inside the rail.
        for id in ["crop.ratio", "crop.rotate", "crop.flip", "crop.undo", "crop.redo", "crop.reset"] {
            let tool = el(id)
            XCTAssertTrue(tool.exists, "\(id) missing: \(app.debugDescription)")
            XCTAssertGreaterThanOrEqual(tool.frame.minX, cancel.frame.minX - 12, "\(id) should sit inside the rail: \(tool.frame)")
            XCTAssertLessThanOrEqual(tool.frame.maxX, app.frame.maxX - 8, "\(id) should not run off the rail: \(tool.frame)")
        }

        // Flip, then the crop's own Undo and Redo; Cancel leaves the photo untouched.
        let flipWasSelected = flip.isSelected
        tap(flip)
        XCTAssertEqual(flip.isSelected, !flipWasSelected)
        let undo = el("crop.undo")
        XCTAssertTrue(undo.isEnabled, app.debugDescription)
        tap(undo)
        XCTAssertEqual(flip.isSelected, flipWasSelected)
        let redo = el("crop.redo")
        XCTAssertTrue(redo.isEnabled, app.debugDescription)
        tap(redo)
        XCTAssertEqual(flip.isSelected, !flipWasSelected)
        tap(cancel)
        XCTAssertTrue(el("ipad.editor.back").waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(el("ipad.editor.darkroom").isSelected)
        XCTAssertFalse(done.exists)

        // Reopen, straighten + pick 3:2, commit with Done.
        revealInRail(cropOpen)
        tap(cropOpen)
        XCTAssertTrue(done.waitForExistence(timeout: 12), app.debugDescription)
        let straighten = app.sliders["拉直"]
        XCTAssertTrue(straighten.waitForExistence(timeout: 5), app.debugDescription)
        straighten.adjust(toNormalizedSliderPosition: 0.54)
        let ratioMenu = el("crop.ratio")
        if ratioMenu.exists && ratioMenu.isEnabled {
            tap(ratioMenu)
            let threeTwo = named(app.buttons, ["3:2", "2:3"])
            if threeTwo.waitForExistence(timeout: 5) {
                tap(threeTwo)
            } else {
                tap(app.buttons["正方形"])
            }
        }
        shot("inline-crop-adjusted")
        tap(done)
        XCTAssertTrue(el("ipad.editor.back").waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(el("ipad.editor.darkroom").isSelected)
        XCTAssertTrue(el("still.darkroomRail").isHittable)
        shot("inline-crop-after-done")

        // Switch to Finish rail and open finished-picture crop inline.
        tap(el("ipad.editor.finish"))
        let finishCrop = el("still.finish.crop")
        for _ in 0..<6 {
            if finishCrop.exists && finishCrop.isHittable { break }
            app.scrollViews.firstMatch.swipeUp()
        }
        tap(finishCrop)
        XCTAssertTrue(done.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertGreaterThan(cancel.frame.minX, app.frame.midX, "Finish inline crop controls should sit in the right rail")
        XCTAssertTrue(app.staticTexts["裁剪成片"].exists, app.debugDescription)
        XCTAssertFalse(app.buttons["拉直"].exists, "Perspective dial menu should not appear in finished-picture crop")
        shot("inline-crop-finish")

        // Switch target inline with the rail's own switch: finished -> source -> finished.
        tap(app.buttons["原图"])
        XCTAssertTrue(app.staticTexts["裁剪"].waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertGreaterThan(cancel.frame.minX, app.frame.midX)
        tap(app.buttons["成片"])
        XCTAssertTrue(app.staticTexts["裁剪成片"].waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertGreaterThan(cancel.frame.minX, app.frame.midX)

        tap(rotate)
        tap(done)
        XCTAssertTrue(el("ipad.editor.back").waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(el("ipad.editor.finish").isSelected)
        shot("inline-crop-finish-after-done")
    }

}

extension PadSmokeUITests {
    func testStillEntrance() {
        start()
        XCTAssertTrue(el("still.studio.open").waitForExistence(timeout: 3))
    }
}

extension PadSmokeUITests {
    func studio(_ value: String)->XCUIElement { el("still.studio."+value) }
    func enterStudio() {
        start()
        tap(studio("open"))
        XCTAssertTrue(studio("pen").waitForExistence(timeout:15),app.debugDescription)
    }
    func testStillPrintRoom() {
        enterStudio()
        shot("21-roll")
        tap(studio("pen"))
        for i in 0...2 { tap(studio("photo.\(i)")) }
        tap(studio("pen"))
        shot("21-mark")
        tap(studio("photo.0"))
        tap(studio("grid"))
        wait(6)
        shot("21-films")
        if !studio("cell.4").label.contains("已选") { tap(studio("cell.4")) }
        wait(3)
        tap(studio("pin"))
        tap(studio("dial.相纸"))
        wait(4)
        shot("21-papers")
        tap(studio("cell.0"))
        wait(1)
        tap(studio("pin"))
        tap(studio("compare"))
        wait(2)
        shot("21-pair")
        tap(studio("focus.高光"))
        XCTAssertTrue(studio("detail").waitForExistence(timeout:30),app.debugDescription)
        wait(2)
        shot("21-highlight")
        tap(app.buttons["三张"])
        wait(5)
        shot("21-matrix")
        tap(studio("zoom"))
        wait()
        tap(studio("back"))
        XCUIDevice.shared.orientation = .portrait
        wait(2)
        tap(studio("grid"))
        wait(2)
        shot("21-portrait")
        tap(studio("single"))
        tap(studio("use"))
        wait(3)
        XCUIDevice.shared.orientation = .landscapeLeft
        tap(studio("roll"))
        tap(studio("story"))
        wait(2)
        shot("21-book")
        tap(studio("later"))
        wait()
        tap(app.buttons["海风"].firstMatch)
        tap(studio("storyApply"))
        tap(app.buttons["确认套用"].firstMatch)
        wait(4)
        shot("21-applied")
        finishBook()
    }
    func finishBook() {
        tap(studio("undoBatch"))
        wait(3)
        shot("21-reverted")
        tap(studio("freeze"))
        tap(app.buttons["开始定影"].firstMatch)
        XCTAssertTrue(studio("backToBook").waitForExistence(timeout:150),app.debugDescription)
        wait()
        shot("21-fixed")
        tap(studio("backToBook"))
        tap(studio("toRoll"))
        tap(studio("close"))
        app.terminate()
        enterStudio()
        tap(studio("story"))
        tap(studio("albums"))
        XCTAssertTrue(app.staticTexts["第 1 版"].firstMatch.waitForExistence(timeout:12) || app.buttons.containing(NSPredicate(format:"label CONTAINS '第 1 版'")).count > 0,app.debugDescription)
        shot("21-albums")
        app.terminate()
        compareDetails()
    }

    func testStillDirect() {
        start()
        cells.firstMatch.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.45)).tap()
        tap(studio("editor"))
        XCTAssertTrue(studio("cell.4").waitForExistence(timeout:15))
        tap(studio("shelf"))
        wait(1)
        shot("21-shelf")
        tap(studio("stock.kodak_portra_400"))
        wait(2)
        tap(studio("single"))
        tap(studio("use"))
        wait(2)
        tap(studio("close"))
        wait(2)
        shot("21-editor")
    }
}

extension PadSmokeUITests {
    // Requires two pinned candidates and one saved edition from testStillPrintRoom.
    func compareDetails() {
        enterStudio()
        tap(studio("photo.0"))
        XCTAssertTrue(studio("detail").waitForExistence(timeout:30),app.debugDescription)
        shot("21-detail")
        tap(studio("grid"))
        tap(studio("dial.光"))
        tap(studio("cell.1"))
        wait(2)
        shot("21-light")
        tap(studio("dial.色"))
        tap(studio("cell.3"))
        wait(2)
        shot("21-colour")
        tap(studio("pin"))
        tap(studio("compare"))
        tap(app.buttons["分割"])
        tap(studio("zoom"))
        XCTAssertTrue(studio("detail").waitForExistence(timeout:30),app.debugDescription)
        wait(2)
        shot("21-wipe")
        tap(app.buttons["闪看"])
        wait(1)
        shot("21-flash")
        tap(app.buttons["三张"])
        wait(6)
        shot("21-trio")
        tap(studio("back"))
        tap(studio("roll"))
        tap(studio("story"))
        tap(app.buttons["一大两小"])
        wait(2)
        shot("21-trifold")
        tap(studio("freeze"))
        tap(app.buttons["开始定影"].firstMatch)
        XCTAssertTrue(studio("backToBook").waitForExistence(timeout:150),app.debugDescription)
        wait(1)
        shot("21-albumFinal")
        tap(studio("backToBook"))
        tap(studio("albums"))
        wait(1)
        XCTAssertTrue(app.buttons.containing(NSPredicate(format:"label CONTAINS '第 2 版'")).count > 0 || app.staticTexts["第 2 版"].firstMatch.waitForExistence(timeout:9),app.debugDescription)
        shot("21-versions")
    }
}

extension PadSmokeUITests {
    func testStillSelectionAndPrint() throws {
        start()
        guard cells.count >= 3 else { throw XCTSkip("Requires three local photos") }
        tap(el("pad.library.select"))
        for i in 0..<3 {
            let item = cells.element(boundBy:i)
            if !item.isSelected { tap(item) }
        }
        shot("21-selection")
        tap(studio("open"))
        XCTAssertTrue(studio("item.2").waitForExistence(timeout:12),app.debugDescription)
        tap(app.buttons["一大两小"])
        wait(2)
        shot("21-layout")
        tap(studio("freeze"))
        tap(app.buttons["开始定影"].firstMatch)
        XCTAssertTrue(studio("backToBook").waitForExistence(timeout:90),app.debugDescription)
        wait(1)
        shot("21-stored")
        tap(studio("backToBook"))
        tap(studio("toRoll"))
        tap(studio("photo.0"))
        tap(studio("grid"))
        if !studio("dial.光").isEnabled { tap(studio("cell.4")) }
        tap(studio("dial.光"))
        tap(studio("single"))
        XCTAssertTrue(studio("detail").waitForExistence(timeout:24),app.debugDescription)
        let a = app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.64))
        let b = app.coordinate(withNormalizedOffset:CGVector(dx:0.60,dy:0.42))
        a.press(forDuration:0.15,thenDragTo:b)
        wait(2)
        shot("21-gesture")
        XCTAssertTrue(studio("use").exists)
        tap(studio("close"))
    }
}

extension PadSmokeUITests {
    /// Use a disposable simulator with the three sample photos from test1Photos.
    func testStill22DraftRelaunch() {
        enterStudio()
        tap(studio("photo.0"))
        tap(studio("grid"))
        let card = studio("cell.4")
        tap(card.label.contains("已选") ? studio("cell.5") : card)
        if studio("single").exists { tap(studio("single")) }
        XCTAssertTrue(studio("draft").waitForExistence(timeout:10),app.debugDescription)
        app.terminate()
        enterStudio()
        tap(studio("photo.0"))
        XCTAssertTrue(studio("draft").waitForExistence(timeout:10),app.debugDescription)
        shot("22-unapplied")
        tap(app.buttons["应用到照片"].firstMatch)
        XCTAssertTrue(studio("draft").waitForNonExistence(timeout:10))
        tap(studio("roll"))
        tap(studio("undoBatch"))
    }

    func testStill22ExportPhotos() {
        start()
        tap(el("pad.library.select"))
        for i in 0..<3 {
            let item = cells.element(boundBy:i)
            if !item.isSelected { tap(item) }
        }
        tap(el("pad.library.export"))
        XCTAssertTrue(el("ipad.export.run").waitForExistence(timeout:40))
        let toggle = el("ipad.export.photos")
        if toggle.value as? String != "1" { tap(toggle) }
        tap(el("ipad.export.run"))
        XCTAssertTrue(el("ipad.export.done").waitForExistence(timeout:90),app.debugDescription)
        shot("22-saved")
        tap(el("ipad.export.done"))
    }
}

extension PadSmokeUITests {
    // Requires an unfinished twelve-print edition in the disposable test catalog.
    // These are opt-in. Never take over an unrelated in-progress batch.
    func testStill22ResumePrint() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "print" else { throw XCTSkip("Needs interrupted print fixture") }
        enterStudio()
        tap(studio("story"))
        let resume = app.buttons["接着做"].firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout:12),app.debugDescription)
        shot("22-continue-print")
        tap(resume)
        app.terminate()
        enterStudio()
        tap(studio("story"))
        tap(resume)
        XCTAssertTrue(studio("backToBook").waitForExistence(timeout:150),app.debugDescription)
        shot("22-printed")
    }

    func testStill22ResumeExport() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "export" else { throw XCTSkip("Needs interrupted export fixture") }
        app.launchArguments = ["--language","zh-Hans"]
        app.launch()
        let resume = app.buttons["接着导"].firstMatch
        tap(resume)
        wait(2)
        XCUIDevice.shared.press(.home)
        wait(2)
        app.activate()
        wait(1)
        app.terminate()
        app.launch()
        shot("22-continue-export")
        tap(resume)
        let done = app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "已导出 50 张")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout:240),app.debugDescription)
        shot("22-export-finished")
    }
}

extension PadSmokeUITests {
    func testStill22ProtectedBatch() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "protected" else { throw XCTSkip("Needs protected photo fixture") }
        enterStudio()
        tap(app.buttons["海风"].firstMatch)
        let apply = studio("all")
        XCTAssertTrue(apply.waitForExistence(timeout:12))
        XCTAssertTrue(apply.label.contains("1 张"),apply.label)
        tap(apply)
        let totals = app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@",
                    "将更改 1 张", "锁定 1 张", "已单独调整 1 张")).firstMatch
        XCTAssertTrue(totals.waitForExistence(timeout:10),app.debugDescription)
        shot("22-protected")
        tap(app.buttons["确认套用"].firstMatch)
        tap(studio("undoBatch"))
        XCTAssertTrue(studio("undoBatch").waitForNonExistence(timeout:10))
    }

    func testStill22CannotClose() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "readonly" else { throw XCTSkip("Needs read-only test folder") }
        enterStudio()
        tap(studio("close"))
        shot("22-save-failure")
        tap(app.buttons["留在这里"].firstMatch)
        tap(studio("close"))
        tap(app.buttons["不保存，直接退出"].firstMatch)
        XCTAssertTrue(el("mac.library.import").waitForExistence(timeout:10))
    }

    func testStill22OldBook() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "legacy" else { throw XCTSkip("Needs Build 21 fixture") }
        enterStudio()
        tap(studio("story"))
        tap(studio("albums"))
        let old = app.buttons.containing(NSPredicate(format:"label CONTAINS '第 3 版'")).firstMatch
        tap(old)
        XCTAssertTrue(studio("backToBook").waitForExistence(timeout:10),app.debugDescription)
        shot("22-legacy")
        tap(studio("backToBook"))
        tap(studio("toRoll"))
        tap(studio("close"))
        XCTAssertTrue(el("mac.library.import").waitForExistence(timeout:10))
    }
}

extension PadSmokeUITests {
    func testStill22LibraryFailure() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "library" else { throw XCTSkip("Needs isolated library write fault") }
        enterStudio()
        tap(studio("photo.0"))
        tap(studio("grid"))
        let card = studio("cell.4")
        tap(card.label.contains("已选") ? studio("cell.5") : card)
        if studio("single").exists { tap(studio("single")) }
        shot("22-inject-storage-error")
        wait(1)
        tap(app.buttons["应用到照片"].firstMatch)
        tap(app.buttons["知道了"].firstMatch)
        let retry = app.buttons["重试"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout:8),app.debugDescription)
        shot("22-write-error")
        wait(1)
        tap(retry)
        XCTAssertTrue(retry.waitForNonExistence(timeout:12),app.debugDescription)
        XCTAssertTrue(studio("draft").waitForNonExistence(timeout:12))
        app.terminate()
        enterStudio()
        XCTAssertTrue(studio("undoBatch").waitForExistence(timeout:8))
    }
    func testStill22Restore() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "restore" else { throw XCTSkip("Needs backup in test library") }
        start()
        tap(app.buttons["更多"].firstMatch)
        tap(app.buttons["设置"].firstMatch)
        tap(el("mac.settings.section.storage"))
        tap(el("still.library.restore"))
        let daily = app.buttons.matching(NSPredicate(format:"label BEGINSWITH '20' AND NOT label CONTAINS '恢复前'")).firstMatch
        tap(daily)
        tap(app.buttons["恢复编辑"].firstMatch)
        let message = app.staticTexts["已恢复编辑"].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout:15),app.debugDescription)
        tap(app.buttons["好"].firstMatch)
        let before = app.buttons.matching(NSPredicate(format:"label CONTAINS '恢复前'")).firstMatch
        shot("22-backups")
        tap(before)
        tap(app.buttons["恢复编辑"].firstMatch)
        XCTAssertTrue(message.waitForExistence(timeout:15),app.debugDescription)
    }
}

extension PadSmokeUITests {
    // Opt in from review23.py on a disposable simulator. File and album
    // contents are checked by the host rather than inferred from this label.
    func testStill23MissingExport() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "missing23" else {
            throw XCTSkip("Requires the generated 50-row journal")
        }
        app.launchArguments = ["--language","zh-Hans"]
        app.launch()
        tap(app.buttons["接着导"].firstMatch)
        let retry = app.buttons["重试失败的"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout:250),app.debugDescription)
        let count = app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "已导出 49 张")).firstMatch
        XCTAssertTrue(count.exists,app.debugDescription)
        tap(app.buttons["查看失败照片"].firstMatch)
        XCTAssertTrue(app.staticTexts["Still23-003.jpg"].waitForExistence(timeout:12),app.debugDescription)
        shot("23-failed-row")
        tap(app.buttons["完成"].firstMatch)
        tap(app.buttons["结束这次导出"].firstMatch)
        XCTAssertTrue(el("mac.library.import").waitForExistence(timeout:15))
    }

    /// On a disposable simulator put one fresh NEF in Files / Review23.
    func testStill23ImportNEF() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "raw23" else {
            throw XCTSkip("Requires Review23/Review23.NEF")
        }
        start()
        folder("Review23")
        tap(el("mac.import.go"))
        let raw = cells.matching(NSPredicate(format:"label BEGINSWITH %@", "Review23")).firstMatch
        XCTAssertTrue(raw.waitForExistence(timeout:90),app.debugDescription)
    }

    /// The first decode must happen after the original edit was captured.
    func testStill23FirstRAW() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "raw23" else {
            throw XCTSkip("Requires an imported and unopened Review23.NEF")
        }
        enterStudio()
        let raw = app.descendants(matching:.any).matching(NSPredicate(
            format:"identifier BEGINSWITH %@ AND label BEGINSWITH %@", "still.studio.photo.", "Review23")).firstMatch
        tap(raw)
        tap(studio("grid"))
        let card = studio("cell.4")
        XCTAssertTrue(card.waitForExistence(timeout:30))
        wait(4)
        tap(card)
        if studio("single").exists { tap(studio("single")) }
        XCTAssertTrue(studio("draft").waitForExistence(timeout:15),app.debugDescription)
        shot("23-first-raw")
        tap(app.buttons["应用到照片"].firstMatch)
        XCTAssertTrue(studio("draft").waitForNonExistence(timeout:25),app.debugDescription)
        tap(studio("roll"))
        XCTAssertTrue(studio("undoBatch").waitForExistence(timeout:10),app.debugDescription)
    }

    /// Requires the disposable three-photo library. The preceding RAW
    /// test, if run, leaves the single applied trial ready to undo.
    func testStill23PickedThenEdited() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "raw23" else {
            throw XCTSkip("Requires the generated review library")
        }
        enterStudio()
        if studio("undoBatch").exists {
            tap(studio("undoBatch"))
            XCTAssertTrue(studio("undoBatch").waitForNonExistence(timeout:10))
        }
        let sheet = app.descendants(matching:.any).matching(NSPredicate(
            format:"identifier BEGINSWITH %@ AND label BEGINSWITH %@", "still.studio.photo.", "plain_bund")).firstMatch
        tap(studio("pen"))
        tap(sheet)
        tap(studio("pen"))
        XCTAssertTrue(sheet.label.contains("已圈中"),sheet.label)
        tap(studio("close"))
        let item = cells.matching(NSPredicate(format:"label BEGINSWITH %@", "plain_bund")).firstMatch
        openStocks(item)
        XCTAssertTrue(el("still.stockList.noFilm").isSelected)
        let film = el("still.stockList.film.negative.cinestill_800t")
        if !film.isHittable { revealInRail(film, in:"still.stockList.film") }
        tap(film)
        XCTAssertTrue(film.isSelected)
        tap(el("ipad.editor.back"))
        tap(studio("open"))
        tap(app.buttons["海风"].firstMatch)
        for id in ["batch","all"] {
            tap(studio(id))
            let message = app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "已单独调整 1 张")).firstMatch
            XCTAssertTrue(message.waitForExistence(timeout:10),app.debugDescription)
            XCTAssertTrue(app.buttons["查看受保护的照片"].firstMatch.exists)
            if id == "all" {
                shot("23-protected-all")
                tap(app.buttons["确认套用"].firstMatch)
                XCTAssertTrue(studio("undoBatch").waitForExistence(timeout:30))
            } else {
                XCTAssertFalse(app.buttons["确认套用"].firstMatch.exists)
                tap(app.buttons["取消"].firstMatch)
            }
        }
        tap(studio("close"))
        openStocks(item)
        if !film.isHittable { revealInRail(film,in:"still.stockList.film") }
        XCTAssertTrue(film.isSelected,app.debugDescription)
    }

    func testStill23PrintThree() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "print23" else {
            throw XCTSkip("Requires three review photos and an empty version list")
        }
        enterStudio()
        tap(studio("pen"))
        for name in ["plain_bund","plain_street","scene_raw_srgb"] {
            let item = app.descendants(matching:.any).matching(NSPredicate(
                format:"identifier BEGINSWITH %@ AND label BEGINSWITH %@", "still.studio.photo.", name)).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout:10))
            if !item.label.contains("已圈中") { tap(item) }
        }
        tap(studio("pen"))
        XCTAssertTrue(studio("picks").label.contains("3"))
        tap(studio("story"))
        tap(studio("freeze"))
        tap(app.buttons["开始定影"].firstMatch)
        XCTAssertTrue(studio("backToBook").waitForExistence(timeout:150),app.debugDescription)
        shot("23-contact-sheet")
        app.terminate()
        enterStudio()
        tap(studio("story"))
        tap(studio("albums"))
        let edition = app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS %@", "第 1 版")).firstMatch
        XCTAssertTrue(edition.waitForExistence(timeout:15),app.debugDescription)
    }

    func testStill23RebuiltPrint() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "corrupt23" else {
            throw XCTSkip("Requires the disposable print and a damaged test index")
        }
        start()
        tap(studio("open"))
        let warning = app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "个定影版本")).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout:20),app.debugDescription)
        tap(app.buttons["知道了"].firstMatch)
        tap(app.buttons["未命名作品"].firstMatch)
        let version = app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "第 1 版")).firstMatch
        tap(version)
        XCTAssertTrue(studio("backToBook").waitForExistence(timeout:20),app.debugDescription)
        shot("23-recovered-edition")
    }

    func testStill23QuoteDoesNotAdopt() throws {
        guard ProcessInfo.processInfo.environment["STILL_QUEUE_FIXTURE"] == "raw23" else {
            throw XCTSkip("Requires the generated review library")
        }
        enterStudio()
        tap(app.buttons["海风"].firstMatch)
        let all = studio("all")
        XCTAssertTrue(all.waitForExistence(timeout:12))
        tap(all)
        tap(app.buttons["取消"].firstMatch)
        tap(studio("close"))
        wait(2)
    }
}
