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

    /// Home → a category: the add form, a zoom push.
    func test1AddForm() {
        let chip = categoryChip()
        let reopen = {
            if !self.formIsOpen { chip.tap(); _ = self.app.buttons["Вчера"].waitForExistence(timeout: 10) }
            sleep(1)
            self.typeAmount()
        }
        reopen()
        snap("add-0-open")
        tree("add")
        // The rocking: a small drag held under the finger, on video.
        record("add-nudge") {
            self.nudge(y: 0.30, dx: 0, dy: 60)
            self.nudge(y: 0.30, dx: 60, dy: 0)
        }
        log("add-nudge", "open=\(formIsOpen)")
        sweep("add", reopen: reopen) { self.formIsOpen }
        reopen()
        record("add-close") { self.swipe(y: 0.30, dx: 0, dy: 260) }
    }

    /// History → a transaction: the edit form, a sheet.
    func test2EditForm() {
        element("home.historyLink").tap()
        sleep(4)
        let reopen = {
            if !self.formIsOpen {
                self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
                _ = self.app.buttons["Вчера"].waitForExistence(timeout: 10)
            }
            sleep(1)
            self.typeAmount()
        }
        reopen()
        snap("edit-0-open")
        tree("edit")
        record("edit-nudge") {
            self.nudge(y: 0.30, dx: 0, dy: 60)
            self.nudge(y: 0.30, dx: 60, dy: 0)
        }
        sweep("edit", reopen: reopen) { self.formIsOpen }
        reopen()
        record("edit-close") { self.swipe(y: 0.35, dx: 0, dy: 260) }
    }

    /// Home → an account card: transfer and top-up, a zoom push.
    func test3TransferFromHome() {
        let reopen = {
            if !self.formIsOpen {
                self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.19)).tap()
                _ = self.app.buttons["Вчера"].waitForExistence(timeout: 10)
            }
            sleep(1)
            self.typeAmount()
        }
        reopen()
        snap("transfer-0-open")
        tree("transfer")
        sweep("transfer", reopen: reopen) { self.formIsOpen }
    }

    /// Finances → accounts → New account: an edit sheet (EditSheetContainer).
    func test4NewAccount() {
        app.tabBars.firstMatch.buttons.element(boundBy: 2).tap()
        _ = element("finances.accountsCard").waitForExistence(timeout: 20)
        element("finances.accountsCard").tap()
        sleep(2)
        snap("account-list")
        let add = app.buttons["Новый счёт"].firstMatch
        let save = app.buttons["Сохранить"].firstMatch
        let reopen = {
            if !save.exists { add.tap(); _ = save.waitForExistence(timeout: 10); sleep(1) }
            let field = self.app.textFields.firstMatch
            if field.exists { field.tap(); field.typeText("Копилка") }
        }
        reopen()
        snap("account-0-open")
        tree("account")
        sweep("account", reopen: reopen, ys: [0.14, 0.25, 0.36, 0.48]) { save.exists }
    }

    /// Settings → Background: the app's one slider, a plain push.
    func test5Slider() {
        element("home.settingsButton").tap()
        sleep(2)
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Фон")).firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        let slider = app.sliders.firstMatch
        let reopen = {
            if !slider.exists {
                row.tap()
                sleep(2)
                if !slider.exists {
                    self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.35)).tap()
                    sleep(2)
                }
            }
        }
        reopen()
        snap("slider-0-open")
        tree("slider")
        guard slider.exists else { return log("slider", "not found") }
        let y = slider.frame.midY / app.frame.height
        log("slider", "frame=\(slider.frame)")
        sweep("slider", reopen: reopen, ys: [y - 0.05, y - 0.025, y, y + 0.025, y + 0.05]) { slider.exists }
    }

    /// Analytics → a trend card: a chart that scrolls sideways on a zoom push.
    func test6InsightChart() {
        app.tabBars.firstMatch.buttons.element(boundBy: 1).tap()
        _ = element("insights.healthScore").waitForExistence(timeout: 180)
        sleep(3)
        let card = element("insights.card.top_spending")
        for _ in 0..<8 where !(card.exists && card.isHittable) { app.swipeUp() }
        guard card.exists else { return log("insight", "card not found") }
        let previous = element("insightDetail.previousPeriod")
        let reopen = {
            if !previous.exists { card.tap(); _ = previous.waitForExistence(timeout: 10); sleep(1) }
        }
        reopen()
        snap("insight-0-open")
        sweep("insight", reopen: reopen, ys: [0.25, 0.45, 0.7]) { previous.exists }
    }

    // MARK: Gestures

    /// At each height a short miss (140 pt), then a longer one (260 pt), down and to the right,
    /// starting a third of the way across; then one to the left, which only moves rows.
    private func sweep(_ name: String, reopen: () -> Void, ys: [CGFloat] = [0.16, 0.24, 0.32, 0.40, 0.48, 0.72], isOpen: () -> Bool) {
        for y in ys {
            let at = "y=\(String(format: "%.3f", y))"
            for (direction, short, long) in [("down", CGSize(width: 0, height: 140), CGSize(width: 0, height: 260)),
                                             ("right", CGSize(width: 140, height: 0), CGSize(width: 260, height: 0))] {
                reopen()
                let before = selected()
                swipe(y: y, dx: short.width, dy: short.height)
                sleep(1)
                if !isOpen() {
                    log(name, "\(at) \(direction) CLOSED by 140pt")
                    snap("\(name)-\(at)-\(direction)-closed")
                    continue
                }
                let after = selected()
                swipe(y: y, dx: long.width, dy: long.height)
                sleep(1)
                log(name, "\(at) \(direction) " + (isOpen() ? "stays" : "CLOSED by 260pt")
                    + (before == after ? "" : " selection \(before) -> \(after)"))
            }
            reopen()
            let before = selected()
            swipe(y: y, dx: -160, dy: 0)
            sleep(1)
            let after = selected()
            log(name, "\(at) left " + (isOpen() ? "stays" : "CLOSED") + (before == after ? "" : " selection \(before) -> \(after)"))
        }
        reopen()
        snap("\(name)-end")
    }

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
