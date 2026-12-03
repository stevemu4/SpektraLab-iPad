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
        let go = el("mac.import.go")
        XCTAssertTrue(go.waitForExistence(timeout: 30))
        XCTAssertTrue(go.wait(for: \.isEnabled, toEqual: true, timeout: 30), app.debugDescription)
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
        let n = cells.count
        photos(); shot("import-photos")
        tap(el("pad.import.options"))
        XCTAssertFalse(app.switches.matching(NSPredicate(format: "label CONTAINS %@", "子文件夹")).firstMatch.exists)
        XCTAssertFalse(named(app.buttons, ["拷贝到文件夹"]).exists)
        shot("import-options")
        let storage = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "拷贝进 Still", "拷贝进 Still")).firstMatch
        reveal(storage)
        tap(named(app.buttons, ["完成", "Done"]))
        tap(el("pad.import.selection")); tap(named(app.buttons, ["取消全选"]))
        XCTAssertTrue(el("mac.import.go").label.contains("3"))
        XCTAssertTrue(el("mac.import.go").isEnabled)
        tap(el("mac.import.go"))
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 40), app.debugDescription)
        XCTAssertEqual(cells.count, n + 3, app.debugDescription)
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
        func file(_ name: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "(label == %@ OR label BEGINSWITH %@) AND elementType != %d", name, name + ",", XCUIElement.ElementType.navigationBar.rawValue)).firstMatch
        }
        let target = file(name)
        if !target.exists { tap(file("Still")) }
        XCTAssertTrue(target.waitForExistence(timeout: 8), app.debugDescription)
        target.tap()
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

}
