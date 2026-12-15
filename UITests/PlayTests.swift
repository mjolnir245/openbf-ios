import XCTest

/// Run against the full engine and the local archive, using real UIKit touches.
@MainActor
final class PlayTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(flight: Bool = false) {
        app.launchArguments = ["-FrameLog", "-TestProfile"]
        if flight { app.launchArguments.append("-FlightTest") }
        app.launch()
        // A connected controller hides the touch buttons on startup.
        let title = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["pad.quick", "pad.toggleUI"]))
        XCTAssertTrue(title.firstMatch.waitForExistence(timeout: 50))
        if !button("quick").exists { tap("toggleUI") }
        XCTAssertTrue(button("quick").waitForExistence(timeout: 50))
    }

    private func button(_ name: String) -> XCUIElement { app.buttons["pad." + name] }

    private func tap(_ name: String, timeout: Double = 12) {
        let control = button(name)
        XCTAssertTrue(control.exists || control.waitForExistence(timeout: timeout), "No \(name) control on screen")
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func deploy(_ map: String, hero: String? = nil, flight: Bool = false) {
        tap(map)
        XCTAssertTrue(button("back").waitForExistence(timeout: 3))
        XCTAssertTrue(button(map).isSelected)
        tap("confirm")
        XCTAssertTrue(button("pause").waitForExistence(timeout: 100))
        for stage in 1...4 {
            if button("fire").exists || (flight && button("jump").exists && button("jump").label == "Take off") { break }
            if let hero, button("nextClass").exists {
                for _ in 0..<16 {
                    let current = button("confirm").value as? String ?? ""
                    print("Hero choice", current)
                    if current.localizedCaseInsensitiveContains(hero) { break }
                    tap("nextClass")
                }
                XCTAssertTrue((button("confirm").value as? String ?? "").localizedCaseInsensitiveContains(hero))
            }
            snapshot("Deployment \(stage)")
            tap("confirm")
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(button(flight ? "jump" : "fire").waitForExistence(timeout: 10))
        snapshot("In game")
    }

    private func stick(_ name: String, dx: CGFloat, dy: CGFloat, hold: TimeInterval) {
        let element = app.descendants(matching: .any)["stick." + name]
        XCTAssertTrue(element.exists)
        let point = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        point.press(forDuration: 0.12, thenDragTo: point.withOffset(CGVector(dx: dx, dy: dy)),
                    withVelocity: .slow, thenHoldForDuration: hold)
    }

    func testQuickHeroes() {
        launch()
        deploy("heroes", hero: "mundi")
        XCTAssertEqual(button("fire").label, "Slash")
        XCTAssertEqual(button("reload").label, "Block")
        XCTAssertFalse(button("swap").exists)
        button("reload").press(forDuration: 0.35)
        for _ in 0..<2 {
            let original = button("secondary").label
            let other = original == "Force Pull" ? "Throw lightsaber" : "Force Pull"
            XCTAssertTrue(["Force Pull", "Throw lightsaber"].contains(original))
            XCTAssertEqual(button("swapAlt").label, "Switch to " + other)
            tap("swapAlt")
            let updated = expectation(for: NSPredicate(format: "label == %@", other), evaluatedWith: button("secondary"))
            wait(for: [updated], timeout: 4)
        }
    }

    func testQuickSpace() {
        launch()
        deploy("space")
    }

    func testControlsGuide() {
        launch()
        tap("help")
        let guide = app.staticTexts["controls.guide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 3))
        XCTAssertTrue(guide.label.contains("Screen Mirroring"))
        snapshot("Controls guide")
        tap("closeHelp")
        XCTAssertTrue(button("quick").waitForExistence(timeout: 3))
        XCTAssertFalse(guide.exists)
    }

    func testPlay() {
        launch()
        snapshot("Title")
        tap("help")
        snapshot("Help")
        tap("closeHelp")
        tap("quick")
        tap("heroes")
        tap("back")
        XCTAssertTrue(button("help").waitForExistence(timeout: 3))
        deploy("quick")
        tap("swap")
        Thread.sleep(forTimeInterval: 0.5)
        snapshot("Secondary weapon")
        tap("swap")
        tap("jump")
        Thread.sleep(forTimeInterval: 1.3)
        tap("stance")
        Thread.sleep(forTimeInterval: 0.7)
        tap("stance")
        let fire = button("fire").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        fire.press(forDuration: 0.3, thenDragTo: fire.withOffset(CGVector(dx: -74, dy: 4)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        tap("reload")
        Thread.sleep(forTimeInterval: 1.1)
        tap("secondary")
        stick("move", dx: -40, dy: -20, hold: 0.65)
        stick("aim", dx: 46, dy: -8, hold: 0.25)
        tap("options")
        snapshot("Actions")
        tap("returnPad")
        tap("pause")
        XCTAssertTrue(button("back").waitForExistence(timeout: 5))
        snapshot("Pause")
        tap("pause")
        XCTAssertTrue(button("fire").waitForExistence(timeout: 5))
    }

    func testMenus() {
        launch()
        for name in ["Profile", "Main menu", "Singleplayer"] {
            tap("confirm")
            Thread.sleep(forTimeInterval: 0.65)
            snapshot(name)
        }
        tap("up")
        tap("confirm")
        XCTAssertTrue(button("prevPage").waitForExistence(timeout: 4))
        snapshot("Instant Action")
        for name in ["Maps", "Modes", "Eras", "Playlist"] {
            tap("confirm")
            Thread.sleep(forTimeInterval: 0.35)
            snapshot(name)
        }
        tap("confirm")
        XCTAssertTrue(button("pause").waitForExistence(timeout: 65))
        snapshot("Mission loaded")
    }

    func testExternalGameplay() throws {
        launch()
        try XCTSkipUnless(button("hoth").waitForExistence(timeout: 3), "Requires a connected TV")
        snapshot("TV connected")
        deploy("hoth")
        tap("swap")
        Thread.sleep(forTimeInterval: 0.5)
        tap("swap")
        stick("aim", dx: 42, dy: -6, hold: 0.22)
        stick("move", dx: 8, dy: -53, hold: 0.92)
        tap("jump")
        Thread.sleep(forTimeInterval: 1.2)
        tap("secondary")
        Thread.sleep(forTimeInterval: 2.2)
        button("fire").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.0)
        snapshot("Playing")
        tap("pause")
        snapshot("Pause")
        tap("pause")
        XCTAssertTrue(button("fire").waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 35)
        snapshot("After playback")
    }

    func testInterruption() {
        launch()
        deploy("quick")
        tap("view")
        Thread.sleep(forTimeInterval: 0.45)
        tap("view")
        tap("zoom")
        Thread.sleep(forTimeInterval: 0.45)
        tap("zoom")
        button("score").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.1)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) ||
                      app.wait(for: .runningBackgroundSuspended, timeout: 3))
        app.activate()
        XCTAssertTrue(button("back").waitForExistence(timeout: 12))
        snapshot("Paused on return")
        tap("pause")
        XCTAssertTrue(button("fire").waitForExistence(timeout: 8))
        tap("jump")
        tap("pause")
    }

    func testGamepad() throws {
        #if targetEnvironment(simulator)
        app.launchArguments = ["-FrameLog", "-TestProfile", "-GamepadTest"]
        app.launch()
        let toggle = button("toggleUI")
        XCTAssertTrue(toggle.waitForExistence(timeout: 60))
        XCTAssertFalse(button("quick").exists)
        let playing = expectation(for: NSPredicate(format: "value == %@", "Infantry"), evaluatedWith: toggle)
        wait(for: [playing], timeout: 90)
        XCTAssertFalse(button("fire").exists)
        snapshot("Controller only")
        tap("toggleUI")
        XCTAssertTrue(button("fire").waitForExistence(timeout: 2))
        tap("toggleUI")
        XCTAssertFalse(button("fire").exists)
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 15))
        XCTAssertTrue(button("fire").exists)
        tap("jump")
        tap("pause")
        XCTAssertTrue(button("back").waitForExistence(timeout: 6))
        #else
        throw XCTSkip("Uses a simulator controller snapshot")
        #endif
    }

    func testSpaceAssault() {
        launch(flight: true)
        deploy("quick", flight: true)
        let lift = button("jump")
        XCTAssertTrue(lift.waitForExistence(timeout: 15))
        let ready = NSPredicate(format: "label == %@", "Take off")
        let parked = expectation(for: ready, evaluatedWith: lift)
        wait(for: [parked], timeout: 20)
        snapshot("Hangar")
        tap("jump")
        let airborne = expectation(for: NSPredicate(format: "label == %@", "Land"), evaluatedWith: lift)
        wait(for: [airborne], timeout: 8)
        stick("move", dx: 0, dy: -56, hold: 2.2)
        snapshot("Launch")
        print("BF_FLIGHT_LAUNCHED")
        stick("aim", dx: 18, dy: -12, hold: 0.35)
        button("fire").press(forDuration: 0.8)
        button("sprint").press(forDuration: 0.6)
        tap("options")
        tap("invertFlight")
        snapshot("Flight settings")
        tap("returnPad")
        stick("aim", dx: 18, dy: -12, hold: 0.35)
        snapshot("Space combat")
        print("BF_FLIGHT_COMBAT")
        tap("pause")
        tap("invertFlight")
        tap("pause")
        XCTAssertTrue(button("stunt").waitForExistence(timeout: 6))
    }

    func testHandoff() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BF_HANDOFF"] == "1",
                          "Use Scripts/test-handoff.sh to control the simulated TV")
        launch()
        XCTAssertFalse(button("hoth").exists)
        deploy("quick")
        print("BF_TEST_CONNECT_TV")
        let connected = app.buttons.matching(NSPredicate(format: "identifier == %@ AND value == %@", "pad.options", "TV connected")).firstMatch
        XCTAssertTrue(connected.waitForExistence(timeout: 60))
        XCTAssertFalse(button("swapAlt").exists)
        snapshot("Phone with display attached")
        print("BF_TEST_RECORD_TV")
        stick("move", dx: 0, dy: -63, hold: 1.6)
        tap("jump")
        stick("aim", dx: -24, dy: -8, hold: 0.5)
        tap("pause")
        XCTAssertTrue(button("back").waitForExistence(timeout: 5))
        tap("pause")
        XCTAssertTrue(button("fire").waitForExistence(timeout: 5))
        print("BF_TEST_DISCONNECT_TV")
        XCTAssertTrue(connected.waitForNonExistence(timeout: 60))
        XCTAssertTrue(button("fire").exists)
        tap("swap")
        snapshot("Phone after disconnect")
        tap("pause")
        print("BF_TEST_HANDOFF_DONE")
    }
}
