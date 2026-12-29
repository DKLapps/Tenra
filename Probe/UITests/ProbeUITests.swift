import XCTest

final class ProbeUITests: XCTestCase {
    let out = ProcessInfo.processInfo.environment["OUT"] ?? "/tmp"
    var app: XCUIApplication!
    var log = ""
    var tag: String { (ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? "x").replacingOccurrences(of: " ", with: "") + "-" }

    func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: "\(out)/\(tag)\(name).png"))
    }
    func drag(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: .init(dx: x1, dy: y1))
            .press(forDuration: 0.02, thenDragTo: w.coordinate(withNormalizedOffset: .init(dx: x2, dy: y2)), withVelocity: 900, thenHoldForDuration: 0.05)
        sleep(1)
    }
    var title: String { app.navigationBars.firstMatch.identifier }

    /// The header's top against the bar's bottom: the same number everywhere, or the page moved.
    func top(_ step: String) {
        let bar = app.navigationBars.firstMatch.frame.maxY
        let page = title.replacingOccurrences(of: "Page ", with: "")
        let h = app.staticTexts["header\(page)"].firstMatch
        log += String(format: " %@[p%@]=%.0f", step, page, h.exists ? h.frame.minY - bar : -999)
    }
    func run(_ v: String) {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchEnvironment = ["VARIANT": v]
        app.launch(); sleep(2)
        log += v; top("open"); shot("\(v)-1open")
        drag(0.8, 0.45, 0.15, 0.45); top("next"); shot("\(v)-2short")
        drag(0.8, 0.45, 0.15, 0.45); top("next2")
        drag(0.5, 0.75, 0.5, 0.45); top("scrolled"); shot("\(v)-3mid")
        drag(0.2, 0.45, 0.85, 0.45); top("prevWithBarSmall"); shot("\(v)-4prev")
        app.swipeDown(); app.swipeDown(); sleep(1); top("down")
        app.buttons["hidebar"].firstMatch.tap(); sleep(1); top("barHidden"); shot("\(v)-5hidden")
        app.buttons["hidebar"].firstMatch.tap(); sleep(1); top("barBack")
        app.buttons.matching(identifier: "deeper").allElementsBoundByIndex.first { $0.isHittable }?.tap(); sleep(1)
        log += " deep=\(title)"
        app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1); top("afterDeep")
        XCUIDevice.shared.press(.home); sleep(2); app.activate(); sleep(2); top("afterHome"); shot("\(v)-6home")
        log += "\n"
        try? log.write(toFile: "\(out)/\(tag)\(v)-log.txt", atomically: true, encoding: .utf8)
    }
    func testB() { run("B") }
    func testF() { run("F") }
    func testN() { run("N") }
    func testH() { run("H") }
    func testI() { run("I") }
    func testK() { run("K") }
    func testL() { run("L") }
}
