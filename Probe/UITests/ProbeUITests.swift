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

    func run(_ v: String) {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchEnvironment = ["VARIANT": v, "OUT": out, "TAG": tag]
        app.launch(); sleep(2)
        shot("\(v)-1top")
        drag(0.5, 0.7, 0.5, 0.45); shot("\(v)-2mid")
        log += "\(v) start=\(title)"
        drag(0.8, 0.5, 0.15, 0.5); log += " swipeNext=\(title)"; shot("\(v)-3empty")
        drag(0.2, 0.5, 0.85, 0.5); log += " swipePrev=\(title)"
        for _ in 0..<5 { app.swipeUp() }
        sleep(1); shot("\(v)-4bottom")
        for _ in 0..<5 { app.swipeDown() }
        sleep(1); shot("\(v)-5back")
        let next = app.buttons["next"].firstMatch
        if next.exists && next.isHittable { next.tap(); sleep(1) }
        log += " chevron=\(title)"
        drag(0.3, 0.5, 0.9, 0.5); log += " midDragRight=\(title)"
        drag(0.0, 0.5, 0.9, 0.5); log += " edge=\(title)\n"
        try? log.write(toFile: "\(out)/\(tag)\(v)-log.txt", atomically: true, encoding: .utf8)
    }
    func testA() { run("A") }
    func testB() { run("B") }
    func testC() { run("C") }
    func testD() { run("D") }
    func testE() { run("E") }
    func testF() { run("F") }
    func testG() { run("G") }
}
