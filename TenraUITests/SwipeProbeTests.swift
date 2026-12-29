//
//  SwipeProbeTests.swift — TEMPORARY, never merged: an audit of where a missed swipe closes a
//  screen. Asserts nothing; each gesture's outcome is a "PROBE|" line in the log and a PNG.
//

import XCTest

final class SwipeProbeTests: XCTestCase {

    private var app: XCUIApplication!
    private var dir: URL!

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard let path = ProcessInfo.processInfo.environment["SHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("SHOT_DIR is not set")
        }
        dir = URL(fileURLWithPath: path)
        app = XCUIApplication()
        app.launchArguments += ["-ScreenshotDemo", "-NoRevenueCat", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_KZ"]
        app.launchEnvironment["SCREENSHOT_DEMO_CURRENCY"] = "KZT"
        app.launch()
        XCTAssertTrue(element("home.historyLink").waitForExistence(timeout: 120), "Home did not load")
        sleep(4)
        log("screen", "size=\(app.frame.size)")
    }

    // MARK: Screens

    private let question = "Закрыть без сохранения?"
    private var asks: Bool { app.staticTexts[question].exists }

    /// A gesture, and what became of the screen: closed, asked or stayed.
    private func outcome(_ name: String, _ what: String, isOpen: () -> Bool, _ gesture: () -> Void) -> String {
        gesture()
        sleep(1)
        let result = asks ? "ASKED" : (isOpen() ? "stays" : "CLOSED")
        log(name, "\(what): \(result)")
        if asks { snap("\(name)-\(what)-asks") }
        return result
    }

    private func stay() {
        if app.buttons["Остаться"].exists { app.buttons["Остаться"].tap() } else {
            log("stay", "no button, a tap outside")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        }
        sleep(1)
    }

    private func expect(_ got: String, _ want: String, _ what: String) {
        if got != want { log("FAIL", "\(what): \(got), not \(want)"); XCTFail("\(what): \(got), not \(want)") }
    }

    private func edgeSwipe() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.45)).withOffset(CGVector(dx: 1, dy: 0))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 300, dy: 0)),
                   withVelocity: XCUIGestureVelocity(rawValue: 1200), thenHoldForDuration: 0)
    }

    private func back() { app.navigationBars.firstMatch.buttons.firstMatch.tap() }

    /// A pushed form: untouched it goes back from the edge at once; typed in, no swipe closes it,
    /// and the edge and the back button ask.
    private func pushedForm(_ name: String, open: () -> Void, isOpen: () -> Bool, type: () -> Void, ys: [CGFloat]) {
        open()
        snap("\(name)-0-open")
        for y in ys { expect(outcome(name, "clean right y=\(y)", isOpen: isOpen) { swipe(y: y, dx: 260, dy: 0) }, "stays", "\(name) untouched, the middle") }
        expect(outcome(name, "clean edge", isOpen: isOpen) { edgeSwipe() }, "CLOSED", "\(name) untouched, the edge")
        open()
        expect(outcome(name, "clean back", isOpen: isOpen) { back() }, "CLOSED", "\(name) untouched, back")
        open()
        type()
        snap("\(name)-1-typed")
        for y in ys {
            for (what, dx, dy) in [("right", 260.0, 0.0), ("down", 0.0, 260.0), ("short right", 140.0, 0.0)] {
                let got = outcome(name, "typed \(what) y=\(y)", isOpen: isOpen) { swipe(y: y, dx: dx, dy: dy) }
                expect(got, "stays", "\(name) typed, \(what)")
                if got == "ASKED" { stay() }
                if got == "CLOSED" { open(); type() }
            }
        }
        expect(outcome(name, "typed edge", isOpen: isOpen) { edgeSwipe() }, "ASKED", "\(name) typed, the edge")
        stay()
        XCTAssertTrue(isOpen(), "\(name) stays after Остаться")
        expect(outcome(name, "typed back", isOpen: isOpen) { back() }, "ASKED", "\(name) typed, back")
        app.buttons["Закрыть"].firstMatch.tap()
        sleep(1)
        log(name, "after Закрыть: " + (isOpen() ? "stays" : "CLOSED"))
        XCTAssertFalse(isOpen(), "\(name) closes on Закрыть")
    }

    /// A sheet: untouched it goes down at once; typed in, the swipe and ✕ ask.
    private func sheetForm(_ name: String, open: () -> Void, isOpen: () -> Bool, type: () -> Void, close: String) {
        open()
        snap("\(name)-0-open")
        expect(outcome(name, "clean down", isOpen: isOpen) { sheetDown() }, "CLOSED", "\(name) untouched, down")
        open()
        type()
        snap("\(name)-1-typed")
        expect(outcome(name, "typed down", isOpen: isOpen) { sheetDown() }, "ASKED", "\(name) typed, down")
        stay()
        XCTAssertTrue(isOpen(), "\(name) stays after Остаться")
        expect(outcome(name, "typed cross", isOpen: isOpen) { app.buttons[close].firstMatch.tap() }, "ASKED", "\(name) typed, ✕")
        app.alerts.firstMatch.buttons["Закрыть"].tap()
        sleep(1)
        log(name, "after Закрыть: " + (isOpen() ? "stays" : "CLOSED"))
        XCTAssertFalse(isOpen(), "\(name) closes on Закрыть")
        // The swipe's own question: Закрыть takes the sheet away.
        open()
        type()
        _ = outcome(name, "typed down again", isOpen: isOpen) { sheetDown() }
        tree("\(name)-question")
        app.alerts.firstMatch.buttons["Закрыть"].tap()
        sleep(1)
        log(name, "after the swipe's Закрыть: " + (isOpen() ? "stays" : "CLOSED"))
        XCTAssertFalse(isOpen(), "\(name) closes on the swipe's Закрыть")
    }

    private func sheetDown() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.11))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 560)),
                   withVelocity: XCUIGestureVelocity(rawValue: 1400), thenHoldForDuration: 0)
    }

    private var addIsOpen: Bool { app.buttons["Дата"].exists && app.buttons["5"].exists }

    /// One tap on the category: did the form open, and what is on the screen when it did not.
    @discardableResult
    private func openAdd(_ what: String) -> Bool {
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Категория")).firstMatch
        log("open", "\(what): chip exists=\(chip.exists) hittable=\(chip.exists && chip.isHittable) frame=\(chip.exists ? "\(chip.frame)" : "-")")
        guard chip.exists else { snap("open-\(what)-nochip"); return false }
        chip.tap()
        for tick in 1...12 {
            usleep(400_000)
            if addIsOpen { log("open", "\(what): OPEN at tick \(tick)"); sleep(1); return true }
        }
        log("open", "\(what): NOT OPEN")
        snap("open-\(what)-failed")
        tree("open-\(what)-failed")
        chip.tap()
        sleep(3)
        log("open", "\(what): second tap open=\(addIsOpen)")
        snap("open-\(what)-second")
        return addIsOpen
    }

    func test1AddForm() {
        snap("open-0-home")
        sleep(6)
        let later = app.buttons["Позже"].firstMatch
        if later.waitForExistence(timeout: 12) { log("open", "overlay"); later.tap(); sleep(3) }
        snap("open-1-home")
        for round in 1...4 {
            guard openAdd("back-\(round)") else { continue }
            back(); sleep(2)
            log("open", "back-\(round): closed=\(!addIsOpen)")
        }
        for round in 1...4 {
            guard openAdd("edge-\(round)") else { continue }
            edgeSwipe(); sleep(2)
            log("open", "edge-\(round): closed=\(!addIsOpen)")
        }
        guard openAdd("middle") else { return }
        for y in [0.2, 0.32, 0.44] { swipe(y: y, dx: 260, dy: 0); sleep(1); log("add", "clean right y=\(y): open=\(addIsOpen)") }
        typeAmount()
        for y in [0.2, 0.32, 0.44] { swipe(y: y, dx: 260, dy: 0); sleep(1); log("add", "typed right y=\(y): open=\(addIsOpen) asks=\(asks)") }
        tree("add-typed")
        let merchant = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Продав")).firstMatch
        if merchant.exists {
            merchant.tap()
            sleep(2)
            snap("add-merchant")
            swipe(y: 0.5, dx: 300, dy: 0)
            sleep(2)
            snap("add-merchant-back")
            log("add", "after the merchants' middle swipe: form=\(addIsOpen)")
        } else { log("add", "no merchant row") }
        guard addIsOpen else { return }
        edgeSwipe(); sleep(1)
        log("add", "edge: asks=\(asks)")
        app.alerts.firstMatch.buttons["Закрыть"].tap(); sleep(2)
        log("add", "after Закрыть: open=\(addIsOpen)")
        openAdd("after-question")
    }

    func test2EditForm() {
        element("home.historyLink").tap()
        sleep(4)
        sheetForm("edit", open: {
            self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
            _ = self.app.buttons["Вчера"].waitForExistence(timeout: 10)
            sleep(2)
        }, isOpen: { self.formIsOpen }, type: typeAmount, close: "Закрыть")
    }

    func test3TransferFromHome() {
        pushedForm("transfer", open: {
            self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.19)).tap()
            _ = self.app.buttons["Вчера"].waitForExistence(timeout: 10)
            sleep(2)
        }, isOpen: { self.formIsOpen }, type: typeAmount, ys: [0.25, 0.36, 0.48])
    }

    func test4NewAccount() {
        app.tabBars.firstMatch.buttons.element(boundBy: 2).tap()
        _ = element("finances.accountsCard").waitForExistence(timeout: 20)
        element("finances.accountsCard").tap()
        sleep(2)
        let save = app.buttons["Сохранить"].firstMatch
        sheetForm("account", open: {
            self.app.buttons["Новый счёт"].firstMatch.tap()
            _ = save.waitForExistence(timeout: 10)
            sleep(2)
        }, isOpen: { save.exists }, type: {
            let field = self.app.textFields.firstMatch
            field.tap()
            field.typeText("Копилка")
        }, close: "Отмена")
    }

    func test5Slider() {
        element("home.settingsButton").tap()
        sleep(2)
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Фон")).firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        row.tap()
        sleep(2)
        let slider = app.sliders.firstMatch
        if !slider.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.35)).tap(); sleep(2) }
        snap("slider-0-open")
        guard slider.exists else { return XCTFail("no slider") }
        let y = slider.frame.midY / app.frame.height
        for miss in [y - 0.05, y - 0.03, y + 0.03, y + 0.05] {
            expect(outcome("slider", "right y=\(miss)", isOpen: { slider.exists }) { swipe(y: miss, dx: 260, dy: 0) }, "stays", "slider, a miss")
        }
        expect(outcome("slider", "edge", isOpen: { slider.exists }) { edgeSwipe() }, "CLOSED", "slider, the edge")
    }

    func test6InsightChart() {
        app.tabBars.firstMatch.buttons.element(boundBy: 1).tap()
        _ = element("insights.healthScore").waitForExistence(timeout: 180)
        sleep(3)
        let card = element("insights.card.top_spending")
        for _ in 0..<8 where !(card.exists && card.isHittable) { app.swipeUp() }
        guard card.exists else { return XCTFail("no card") }
        card.tap()
        let bar = app.navigationBars["Топ категория расходов"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "the insight did not open")
        sleep(2)
        snap("insight-0-open")
        for y in [0.25, 0.45, 0.7] {
            expect(outcome("insight", "right y=\(y)", isOpen: { bar.exists }) { swipe(y: y, dx: 260, dy: 0) }, "stays", "chart, a miss")
        }
        expect(outcome("insight", "edge", isOpen: { bar.exists }) { edgeSwipe() }, "CLOSED", "chart, the edge")
    }

    // MARK: Gestures

    private func swipe(y: CGFloat, dx: CGFloat, dy: CGFloat) {
        let x: CGFloat = dx < 0 ? 0.7 : 0.3
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: dx, dy: dy)),
                   withVelocity: XCUIGestureVelocity(rawValue: 1200), thenHoldForDuration: 0)
    }

    private func nudge(y: CGFloat, dx: CGFloat, dy: CGFloat) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: y))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: dx, dy: dy)),
                   withVelocity: XCUIGestureVelocity(rawValue: 150), thenHoldForDuration: 1.5)
        sleep(1)
    }

    // MARK: Helpers

    private var formIsOpen: Bool { app.buttons["Вчера"].exists && app.buttons["Дата"].exists }

    private func typeAmount() {
        for key in ["4", "5"] where app.buttons[key].exists { app.buttons[key].tap() }
    }

    private func selected() -> [String] {
        app.buttons.matching(NSPredicate(format: "selected == true")).allElementsBoundByIndex.map(\.label)
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func categoryChip() -> XCUIElement {
        let chips = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Категория"))
        for _ in 0..<5 where !(chips.firstMatch.exists && chips.firstMatch.isHittable) { app.swipeUp(velocity: .slow) }
        return chips.firstMatch
    }

    private func log(_ name: String, _ text: String) { print("PROBE|\(name)|\(text)") }

    private func snap(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
    }

    private func tree(_ name: String) {
        try? app.debugDescription.write(to: dir.appendingPathComponent("\(name)-tree.txt"), atomically: true, encoding: .utf8)
    }

    /// The workflow's shell films the simulator while `rec` holds a name.
    private func record(_ name: String, _ body: () -> Void) {
        let marker = dir.appendingPathComponent("rec")
        try? name.write(to: marker, atomically: true, encoding: .utf8)
        sleep(4)
        body()
        sleep(2)
        try? FileManager.default.removeItem(at: marker)
        sleep(3)
    }
}
