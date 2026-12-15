import XCTest
import GameController
import UIKit

/// The same view that runs on iPhone, with one stable UITouch per finger.
/// No running game, network or controller is needed for these input checks.
@MainActor
final class ControlTests: XCTestCase {
    private final class Finger: UITouch {
        var point = CGPoint.zero
        override func location(in view: UIView?) -> CGPoint { point }
    }

    private func make(_ page: GamePage = .soldier, tv: Bool = false,
                      size: CGSize = CGSize(width: 814, height: 409), flags: UInt32 = 3072) -> TouchControllerView {
        let view = TouchControllerView(frame: CGRect(origin: .zero, size: size))
        view.setExternal(tv)
        var state = BFStatus()
        state.screen = page.rawValue
        state.flags = flags
        view.update(state)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        _ = view.read()
        return view
    }

    private func position(_ id: String, _ view: TouchControllerView) throws -> CGPoint {
        try XCTUnwrap(view.subviews.first { !$0.isHidden && $0.accessibilityIdentifier == id }, id).center
    }

    private func down(_ id: String, _ view: TouchControllerView) throws -> Finger {
        let finger = Finger()
        finger.point = try position(id, view)
        view.touchesBegan([finger], with: nil)
        return finger
    }

    private func drag(_ finger: Finger, _ dx: CGFloat, _ dy: CGFloat, _ view: TouchControllerView) {
        finger.point.x += dx
        finger.point.y += dy
        view.touchesMoved([finger], with: nil)
    }

    private func tap(_ name: String, _ view: TouchControllerView) throws {
        let finger = try down("pad." + name, view)
        view.touchesEnded([finger], with: nil)
        view.layoutIfNeeded()
    }

    func testControllerVisibilityAndDisconnect() throws {
        for tv in [false, true] {
            let view = make(tv: tv)
            let left = try down("stick.move", view)
            drag(left, 0, -60, view)
            let controller = GCController.withExtendedGamepad()
            view.useControllers([controller])
            view.layoutIfNeeded()
            XCTAssertFalse(view.touchUIVisible)
            XCTAssertEqual(view.read().moveY, 0)
            let visible = view.subviews.filter { !$0.isHidden && ($0 is StickView || $0 is PadButton) }
            XCTAssertEqual(visible.map(\.accessibilityIdentifier), ["pad.toggleUI"])
            let ignored = Finger()
            ignored.point = CGPoint(x: 120, y: 260)
            view.touchesBegan([ignored], with: nil)
            drag(ignored, 0, -50, view)
            XCTAssertEqual(view.read().moveY, 0)
            try tap("toggleUI", view)
            XCTAssertTrue(view.touchUIVisible)
            view.useControllers([controller])
            let fire = try down("pad.fire", view)
            let pad = try XCTUnwrap(controller.extendedGamepad)
            pad.leftThumbstick.setValueForXAxis(0, yAxis: 1)
            XCTAssertEqual(view.read().moveY, 1, accuracy: 0.01)
            XCTAssertEqual(view.read().held, 1)
            view.touchesEnded([fire], with: nil)
            try tap("toggleUI", view)
            XCTAssertFalse(view.touchUIVisible)
            pad.rightTrigger.setValue(1)
            XCTAssertEqual(view.read().held, 1)
            view.useControllers([])
            view.layoutIfNeeded()
            XCTAssertTrue(view.touchUIVisible)
            let released = view.read()
            XCTAssertEqual(released.held | released.tapped, 0)
            XCTAssertEqual(released.moveY, 0)
            XCTAssertEqual(released.flags & 2, 2)
            _ = try position("pad.fire", view)
            _ = try position("stick.move", view)
        }
    }

    func testControllerSwitchAndOverlayLayout() throws {
        let first = GCController.withExtendedGamepad()
        let second = GCController.withExtendedGamepad()
        let view = make(.flight, size: CGSize(width: 667, height: 375))
        view.useControllers([first, second])
        view.layoutIfNeeded()
        let toggle = try XCTUnwrap(view.subviews.first { $0.accessibilityIdentifier == "pad.toggleUI" })
        XCTAssertGreaterThan(toggle.frame.minY, view.bounds.midY)
        XCTAssertEqual(toggle.bounds.width, 32)
        XCTAssertEqual(toggle.accessibilityLabel, "Show touch controls")
        XCTAssertFalse(toggle.subviews.contains { $0 is UILabel && !$0.isHidden })
        // Just outside the visible circle but inside the 44-point target.
        let finger = Finger()
        finger.point = CGPoint(x: toggle.center.x - 21, y: toggle.center.y)
        view.touchesBegan([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        view.layoutIfNeeded()
        XCTAssertEqual(toggle.accessibilityLabel, "Hide touch controls")
        for button in view.subviews where button is PadButton && button !== toggle && !button.isHidden {
            XCTAssertFalse(button.frame.intersects(toggle.frame))
        }
        view.useControllers([second, first])
        XCTAssertTrue(view.touchUIVisible)
        view.useControllers([second])
        XCTAssertFalse(view.touchUIVisible)
        first.extendedGamepad?.rightTrigger.setValue(1)
        XCTAssertEqual(view.read().held, 0)
        second.extendedGamepad?.rightTrigger.setValue(1)
        XCTAssertEqual(view.read().held, 1)
    }

    func testGamepadActionsAndAxes() throws {
        let view = make()
        let controller = GCController.withExtendedGamepad()
        let pad = try XCTUnwrap(controller.extendedGamepad)
        view.useControllers([controller])
        pad.leftThumbstick.setValueForXAxis(0.03, yAxis: -0.05)
        pad.rightThumbstick.setValueForXAxis(0.7, yAxis: 0.5)
        pad.rightTrigger.setValue(1)
        pad.buttonA.setValue(1)
        let sample = view.read()
        XCTAssertEqual(sample.held, 3)
        XCTAssertEqual(sample.tapped, 3)
        XCTAssertEqual(sample.moveY, 0)
        XCTAssertGreaterThan(sample.aimX, 0)
        XCTAssertGreaterThan(sample.aimY, 0)
        XCTAssertEqual(view.read().tapped, 0)
        pad.buttonA.setValue(0)
        pad.rightTrigger.setValue(0)
        pad.buttonMenu.setValue(1)
        XCTAssertEqual(view.read().tappedMenu, 64)
        var state = BFStatus()
        state.screen = GamePage.pause.rawValue
        view.update(state)
        let pause = view.read()
        XCTAssertEqual(pause.heldMenu | pause.tappedMenu, 0)
        XCTAssertEqual(pause.aimX, 0)
        pad.buttonMenu.setValue(0)
        pad.buttonA.setValue(1)
        XCTAssertEqual(view.read().tappedMenu, 16)
        state.screen = GamePage.soldier.rawValue
        view.update(state)
        XCTAssertEqual(view.read().held, 0)
    }

    func testGamepadDeploymentAndFlight() throws {
        let view = make(.title)
        let controller = GCController.withExtendedGamepad()
        let pad = try XCTUnwrap(controller.extendedGamepad)
        view.useControllers([controller])
        pad.buttonX.setValue(1)
        XCTAssertEqual(view.read().quickMatch, 0)
        pad.buttonX.setValue(0)
        pad.dpad.setValueForXAxis(0, yAxis: -1)
        XCTAssertEqual(view.read().quickMatch, 0)
        pad.dpad.setValueForXAxis(0, yAxis: 0)
        pad.buttonA.setValue(1)
        XCTAssertEqual(view.read().quickMatch, 2)
        pad.buttonA.setValue(0)
        XCTAssertEqual(view.read().quickMatch, 0)
        pad.buttonX.setValue(0)
        var state = BFStatus()
        state.screen = GamePage.unit.rawValue
        view.update(state)
        pad.rightShoulder.setValue(1)
        XCTAssertEqual(view.read().tapped, 1 << 13)
        pad.rightShoulder.setValue(0)
        pad.buttonA.setValue(1)
        XCTAssertEqual(view.read().tapped, 1 << 20)
        state.screen = GamePage.flight.rawValue
        view.update(state)
        XCTAssertEqual(view.read().held, 0)
        pad.buttonA.setValue(0)
        _ = view.read()
        pad.buttonA.setValue(1)
        XCTAssertEqual(view.read().tapped, 2)
        pad.buttonA.setValue(0)
        pad.leftShoulder.setValue(1)
        pad.rightThumbstick.setValueForXAxis(-1, yAxis: 0)
        let sample = view.read()
        XCTAssertEqual(sample.held, 8)
        XCTAssertEqual(sample.moveY, 1)
        XCTAssertLessThan(sample.aimX, 0)
        XCTAssertFalse(view.touchUIVisible)
    }

    func testPowerPolicy() {
        XCTAssertEqual(RenderPower.level(saver: false, lowPower: false, thermal: .nominal), 0)
        XCTAssertEqual(RenderPower.level(saver: true, lowPower: false, thermal: .fair), 1)
        XCTAssertEqual(RenderPower.level(saver: false, lowPower: true, thermal: .nominal), 2)
        XCTAssertEqual(RenderPower.level(saver: true, lowPower: false, thermal: .serious), 3)
        XCTAssertEqual(RenderPower.level(saver: false, lowPower: true, thermal: .critical), 3)
    }

    func testBatterySaverSwitch() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "batterySaver")
        defer { defaults.set(previous, forKey: "batterySaver") }
        defaults.removeObject(forKey: "batterySaver")
        let view = make(size: CGSize(width: 667, height: 375))
        XCTAssertTrue(view.batterySaver)
        try tap("options", view)
        try tap("batterySaver", view)
        XCTAssertFalse(view.batterySaver)
        XCTAssertFalse(make(tv: true).batterySaver)
        XCTAssertEqual(view.read().tapped, 0)
        try tap("returnPad", view)
        view.isGuest = true
        try tap("options", view)
        XCTAssertFalse(view.subviews.contains { !$0.isHidden && $0.accessibilityIdentifier == "pad.batterySaver" })
    }

    func testRunAndDragFire() throws {
        let view = make()
        XCTAssertTrue(view.isMultipleTouchEnabled)
        let left = try down("stick.move", view)
        let right = try down("pad.fire", view)
        drag(left, 0, -52, view)
        drag(right, -48, -16, view)
        let first = view.read()
        XCTAssertGreaterThan(first.moveY, 0.9)
        XCTAssertEqual(first.held, 1)
        XCTAssertEqual(first.tapped, 1)
        XCTAssertLessThan(first.yaw, 0)
        XCTAssertGreaterThan(first.pitch, 0)
        let second = view.read()
        XCTAssertEqual(second.tapped, 0)
        XCTAssertEqual(second.held, 1)
        XCTAssertEqual(second.yaw, 0)
        view.touchesEnded([left], with: nil)
        let standing = view.read()
        XCTAssertEqual(standing.moveY, 0)
        XCTAssertEqual(standing.held, 1)
        view.touchesEnded([right], with: nil)
        XCTAssertEqual(view.read().held, 0)
    }

    func testTVMoveAimFireAndJumpTogether() throws {
        let view = make(tv: true)
        let left = try down("stick.move", view)
        let right = try down("stick.aim", view)
        let trigger = try down("pad.fire", view)
        drag(left, -46, -46, view)
        drag(right, 56, 12, view)
        try tap("jump", view)
        let sample = view.read()
        XCTAssertEqual(sample.held, 1)
        XCTAssertEqual(sample.tapped, 3)
        XCTAssertLessThan(sample.moveX, -0.5)
        XCTAssertGreaterThan(sample.moveY, 0.5)
        XCTAssertGreaterThan(sample.yaw, 0)
        XCTAssertLessThan(sample.pitch, 0)
        XCTAssertEqual(sample.aimX, 0)
        view.touchesCancelled([trigger], with: nil)
        let stillLooking = view.read()
        XCTAssertEqual(stillLooking.held, 0)
        XCTAssertEqual(stillLooking.yaw, 0)
        drag(right, 8, 0, view)
        XCTAssertGreaterThan(view.read().yaw, 0)
        view.touchesEnded([left, right], with: nil)
        let done = view.read()
        XCTAssertEqual(done.moveX, 0)
        XCTAssertEqual(done.aimX, 0)
    }

    func testSameGameplayControlsAndAutomaticTurnSpeed() throws {
        for page in [GamePage.soldier, .vehicle, .flight] {
            let view = make(page, flags: 3073)
            func frames() -> [String: CGRect] {
                var result: [String: CGRect] = [:]
                for v in view.subviews where !v.isHidden && (v is PadButton || v is StickView) {
                    result[v.accessibilityIdentifier!] = v.frame
                }
                return result
            }
            func turn() throws -> Float {
                let finger = try down("pad.fire", view)
                drag(finger, -24, 0, view)
                let sample = view.read()
                view.touchesEnded([finger], with: nil)
                return page == .flight ? sample.aimX : sample.yaw
            }
            let original = frames()
            let normal = try turn()
            XCTAssertLessThan(normal, 0)
            view.setExternal(true)
            view.layoutIfNeeded()
            XCTAssertEqual(frames(), original)
            XCTAssertEqual(try turn(), normal * 0.85, accuracy: 0.0001)
            view.setExternal(false)
            view.layoutIfNeeded()
            XCTAssertEqual(try turn(), normal, accuracy: 0.0001)
        }
    }

    func testPhoneStickChoiceCarriesOverToTV() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "phoneStick")
        defer { defaults.set(previous, forKey: "phoneStick") }
        defaults.set(true, forKey: "phoneStick")
        let view = make()
        view.setExternal(true)
        view.layoutIfNeeded()
        let right = try down("stick.aim", view)
        drag(right, 50, 0, view)
        let sample = view.read()
        XCTAssertGreaterThan(sample.aimX, 0)
        XCTAssertEqual(sample.yaw, 0)
        XCTAssertEqual(view.read().aimX, sample.aimX)
    }

    func testCombatFeedback() {
        var feedback = CombatFeedback()
        var state = BFStatus()
        state.screen = GamePage.soldier.rawValue
        state.health = 1
        state.flags = 3072
        state.secondary = 4
        func advance(_ time: Double, _ change: (inout BFStatus) -> Void) -> CombatFeedback.Event? {
            let old = state
            state.tick += 1
            change(&state)
            return feedback.event(from: old, to: state, now: time)
        }
        XCTAssertNil(advance(0) { _ in })
        XCTAssertEqual(advance(1) { $0.shots += 1 }, .shot)
        XCTAssertNil(advance(1.02) { $0.shots += 1 })
        XCTAssertEqual(advance(1.1) { $0.shots += 1 }, .shot)
        XCTAssertNil(advance(2) { $0.weapon += 1; $0.shots += 1 })
        XCTAssertEqual(advance(3) { $0.secondary -= 1 }, .grenade)
        XCTAssertNil(advance(4) { $0.secondarySlot += 1; $0.secondary -= 1 })
        XCTAssertEqual(advance(5) { $0.health = 0.7; $0.shots += 1 }, .hit)
        XCTAssertNil(advance(5.05) { $0.health = 0.6 })
        XCTAssertNil(advance(6) { $0.health = 1 })
        XCTAssertNil(advance(7) { $0.screen = GamePage.pause.rawValue; $0.health = 0 })
    }

    func testFlightBoardLaunchInvertAndFireWithoutLifting() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "invertFlightY")
        defer { defaults.set(previous, forKey: "invertFlightY") }
        for tv in [false, true] {
            defaults.set(false, forKey: "invertFlightY")
            let view = make(tv: tv)
            let left = try down("stick.move", view)
            drag(left, 0, -58, view)
            var state = BFStatus()
            state.screen = GamePage.flight.rawValue
            state.health = 1
            state.flags = 4096 | 8192
            view.update(state)
            view.layoutIfNeeded()
            let lift = try XCTUnwrap(view.subviews.first { $0.accessibilityIdentifier == "pad.jump" })
            XCTAssertEqual(lift.accessibilityLabel, "Take off")
            XCTAssertGreaterThan(lift.bounds.width, 100)
            try tap("jump", view)
            XCTAssertEqual(view.read().tapped, 2)
            state.flags = 4096 | 32768
            view.update(state)
            view.layoutIfNeeded()
            XCTAssertEqual(lift.accessibilityLabel, "Land")
            XCTAssertFalse(view.subviews.contains { !$0.isHidden && $0.accessibilityIdentifier == "pad.use" })
            func steer() throws -> BFInput {
                let fire = try down("pad.fire", view)
                drag(fire, -18, -24, view)
                let sample = view.read()
                view.touchesEnded([fire], with: nil)
                return sample
            }
            let first = try steer()
            XCTAssertGreaterThan(first.aimY, 0)
            XCTAssertEqual(first.held, 1)
            try tap("options", view)
            try tap("invertFlight", view)
            try tap("returnPad", view)
            let second = try steer()
            XCTAssertEqual(second.aimY, -first.aimY)
            XCTAssertEqual(second.aimX, first.aimX)
            XCTAssertEqual(second.moveY, 1, accuracy: 0.001)
            XCTAssertEqual(second.held, 1)
            XCTAssertTrue(defaults.bool(forKey: "invertFlightY"))
            view.touchesEnded([left], with: nil)
        }
    }

    func testFlightBoostSteeringAndBrakePriority() throws {
        let view = make(.flight)
        let boost = try down("pad.sprint", view)
        drag(boost, 34, 0, view)
        var sample = view.read()
        XCTAssertEqual(sample.moveY, 1)
        XCTAssertGreaterThan(sample.aimX, 0.5)
        let power = try down("stick.move", view)
        drag(power, 0, 64, view)
        sample = view.read()
        XCTAssertEqual(sample.moveY, -1, accuracy: 0.001)
        view.touchesEnded([boost], with: nil)
        XCTAssertEqual(view.read().aimX, 0)
        view.touchesEnded([power], with: nil)
        XCTAssertEqual(view.read().moveY, 0)
    }

    func testFlightFeedbackAndBearings() {
        var combat = CombatFeedback()
        var state = BFStatus()
        state.screen = GamePage.flight.rawValue
        state.flags = 4096 | 8192
        state.health = 1
        func advance(_ change: (inout BFStatus) -> Void) -> CombatFeedback.Event? {
            let old = state
            change(&state)
            state.tick += 1
            return combat.event(from: old, to: state, now: Double(state.tick))
        }
        XCTAssertEqual(advance { $0.flags = 4096 }, .launch)
        XCTAssertEqual(advance { $0.flags |= 16384 }, .boost)
        XCTAssertNil(advance { _ in })
        XCTAssertEqual(advance { $0.shots += 2 }, .shot)
        XCTAssertEqual(advance { $0.flags |= 2 << 20 }, .hit)
        XCTAssertNil(advance { _ in })
        XCTAssertEqual(advance { $0.health = 0.8 }, .hit)
        XCTAssertEqual(FlightReadout.bearing(state.flags >> 20), "BEHIND")
        XCTAssertEqual(FlightReadout.bearing(15), "")
        let hud = FlightReadout()
        state.flags |= 3 << 16
        state.clip = 240
        hud.update(state)
        func visibleText() -> [String] {
            hud.subviews.compactMap { $0.isHidden ? nil : ($0 as? UILabel)?.text }
        }
        let indicator = hud.subviews.first { $0.accessibilityIdentifier == "flight.hitIndicator" } as? UIImageView
        XCTAssertEqual(indicator?.isHidden, false)
        XCTAssertEqual(indicator?.alpha ?? 0, 0.30, accuracy: 0.001)
        XCTAssertEqual(indicator?.image, UIImage(systemName: "arrow.down"))
        XCTAssertFalse(visibleText().contains("HIT FROM BEHIND"))
        XCTAssertTrue(visibleText().contains { $0.contains("ENEMY LEFT  240m") })

        state.flags = (state.flags & ~UInt32(0xF00000)) | (4 << 20)
        hud.update(state)
        XCTAssertEqual(indicator?.image, UIImage(systemName: "arrow.right"))

        state.flags &= ~UInt32(4096)
        hud.update(state)
        XCTAssertEqual(indicator?.isHidden, true)
        XCTAssertTrue(visibleText().contains("HIT FROM RIGHT"))

        state.flags = (state.flags & ~UInt32(0xF00000)) | 4096
        hud.update(state)
        XCTAssertEqual(indicator?.isHidden, true)
    }

    func testAutomaticSprint() throws {
        for tv in [false, true] {
            let view = make(tv: tv)
            var now = 10.0
            view.inputTime = { now }
            XCTAssertFalse(view.subviews.contains { !$0.isHidden && $0.accessibilityIdentifier == "pad.sprint" })
            let left = try down("stick.move", view)
            drag(left, 0, -32, view)
            now += 2
            XCTAssertEqual(view.read().held, 0)
            drag(left, 4, -30, view)
            now = 12.99
            XCTAssertEqual(view.read().held, 0)
            now = 13
            XCTAssertEqual(view.read().held, 8)
            try tap("use", view)
            XCTAssertEqual(view.read().tapped, 64)
            try tap("options", view)
            try tap("returnPad", view)
            XCTAssertEqual(view.read().held, 8)
            drag(left, 60, 0, view)
            XCTAssertEqual(view.read().held, 0)
            now += 2
            XCTAssertEqual(view.read().held, 0)
            drag(left, -60, 0, view)
            XCTAssertEqual(view.read().held, 0)
            now += 1
            XCTAssertEqual(view.read().held, 8)
            view.touchesEnded([left], with: nil)
            XCTAssertEqual(view.read().held, 0)
            let next = try down("stick.move", view)
            drag(next, 0, -60, view)
            now += 0.8
            view.setExternal(!tv)
            now += 1
            XCTAssertEqual(view.read().held, 0)
        }
    }

    func testBoostStaysManual() throws {
        for page in [GamePage.vehicle, .flight] {
            let view = make(page)
            var now = 1.0
            view.inputTime = { now }
            let left = try down("stick.move", view)
            drag(left, 0, -60, view)
            now += 2
            XCTAssertEqual(view.read().held, 0)
            let boost = try down("pad.sprint", view)
            XCTAssertEqual(view.read().held, 8)
            view.touchesEnded([boost], with: nil)
            XCTAssertEqual(view.read().held, 0)
        }
    }

    func testShortTapsAreReadOnce() throws {
        let view = make()
        for (name, bit) in [("jump", 1), ("stance", 2), ("zoom", 4),
                            ("reload", 5), ("use", 6), ("swap", 7), ("secondary", 8),
                            ("score", 14), ("view", 27)] {
            try tap(name, view)
            let state = view.read()
            XCTAssertEqual(state.tapped, UInt32(1) << bit, name)
            XCTAssertEqual(state.held, 0, name)
            XCTAssertEqual(view.read().tapped, 0, name)
        }
        let finger = try down("pad.secondary", view)
        view.touchesCancelled([finger], with: nil)
        XCTAssertEqual(view.read().tapped, 0)
    }

    func testRouteAndScreenChangesCancelInput() throws {
        let view = make()
        let move = try down("stick.move", view)
        drag(move, 0, -67, view)
        let fire = try down("pad.fire", view)
        view.setExternal(true)
        view.layoutIfNeeded()
        var input = view.read()
        XCTAssertEqual(input.moveY, 0)
        XCTAssertEqual(input.held | input.tapped, 0)
        XCTAssertEqual(input.flags & 2, 2)
        view.touchesEnded([move, fire], with: nil)
        let grenade = try down("pad.secondary", view)
        var status = BFStatus()
        status.screen = GamePage.pause.rawValue
        view.update(status)
        view.layoutIfNeeded()
        view.touchesEnded([grenade], with: nil)
        input = view.read()
        XCTAssertEqual(input.held | input.tapped | input.heldMenu | input.tappedMenu, 0)
        try tap("pause", view)
        XCTAssertEqual(view.read().tappedMenu, 64)
    }

    func testMoreShowsOnlyAdditionalActions() throws {
        for tv in [false, true] {
            for page in [GamePage.menu, .pause, .missions, .map, .results, .profile, .soldier, .vehicle, .flight] {
                let view = make(page, tv: tv, size: CGSize(width: 667, height: 375))
                try tap("options", view)
                let visible = Set(view.subviews.filter { !$0.isHidden }.compactMap { $0.accessibilityIdentifier })
                var expected = ["help", "returnPad", "batterySaver", "aimSpeed",
                                page == .flight ? "invertFlight" : "aimMode"]
                switch page {
                case .profile: expected += ["square", "symbols"]
                case .soldier: expected += ["swapAlt", "objective", "follow", "hold", "ease", "advance"]
                case .flight: expected += ["previousSeat", "use"]
                default: break
                }
                XCTAssertEqual(Set(visible.filter { $0.hasPrefix("pad.") }),
                               Set(expected.map { "pad." + $0 }), page.title)
                try tap("returnPad", view)
                _ = try position("pad.options", view)
            }
        }
    }

    func testContextsAndExtraActions() throws {
        let view = make()
        for (name, bit) in [("follow", 9), ("hold", 10), ("ease", 11), ("advance", 12), ("swapAlt", 15)] {
            try tap("options", view)
            try tap(name, view)
            XCTAssertEqual(view.read().tapped, UInt32(1) << bit, name)
        }
        let unit = make(.unit)
        try tap("nextClass", unit)
        XCTAssertEqual(unit.read().tapped, 1 << 13)
        try tap("confirm", unit)
        XCTAssertEqual(unit.read().tapped, 1 << 20)
        let vehicle = make(.vehicle)
        try tap("previousSeat", vehicle)
        XCTAssertEqual(vehicle.read().tapped, (1 << 14) | (1 << 7))
        let flight = make(.flight)
        try tap("reverse", flight)
        XCTAssertEqual(flight.read().tapped, 1 << 28)
        try tap("stunt", flight)
        XCTAssertEqual(flight.read().tapped, 1 << 29)
        let hero = make(flags: 1)
        try tap("acceptHero", hero)
        XCTAssertEqual(hero.read().tapped, 1 << 24)
        try tap("declineHero", hero)
        XCTAssertEqual(hero.read().tapped, 1 << 25)
    }

    func testOverlaySounds() throws {
        var cues: [MenuCue] = []
        let title = make(.title)
        title.playCue = { cues.append($0) }
        try tap("help", title)
        try tap("closeHelp", title)
        try tap("quick", title)
        try tap("heroes", title)
        try tap("back", title)
        _ = title.read()
        title.layoutIfNeeded()
        try tap("space", title)
        try tap("confirm", title)
        _ = title.read()
        _ = title.read()
        XCTAssertEqual(cues, [.accept, .exit, .accept, .select, .cancel, .accept, .accept])

        cues.removeAll()
        let field = make()
        field.playCue = { cues.append($0) }
        try tap("jump", field)
        try tap("options", field)
        try tap("returnPad", field)
        XCTAssertEqual(cues, [.accept, .exit])
    }

    func testQuickMapConfirmation() throws {
        for tv in [false, true] {
            let view = make(.title, tv: tv)
            try tap("heroes", view)
            XCTAssertEqual(view.read().quickMatch, 0)
            try tap("back", view)
            XCTAssertEqual(view.read().quickMatch, 0)
            view.layoutIfNeeded()
            for (name, id) in [("quick", 1), ("hoth", 2), ("endor", 3), ("space", 4), ("heroes", 5)] {
                try tap("quick", view)
                XCTAssertEqual(view.read().quickMatch, 0)
                try tap(name, view)
                XCTAssertEqual(view.read().quickMatch, 0)
                try tap("confirm", view)
                XCTAssertEqual(view.read().quickMatch, UInt32(id))
                view.layoutIfNeeded()
                XCTAssertEqual(view.read().quickMatch, 0)
            }
        }
    }

    func testLayoutsFit() {
        for size in [CGSize(width: 814, height: 409), CGSize(width: 824, height: 419),
                     CGSize(width: 667, height: 375), CGSize(width: 680, height: 354)] {
            for tv in [false, true] {
                for page in [GamePage.title, .menu, .side, .post, .unit, .missions, .soldier, .flight, .vehicle, .pause] {
                    let v = make(page, tv: tv, size: size, flags: 3073)
                    let controls = v.subviews.filter { ($0 is PadButton || $0 is StickView) && !$0.isHidden }
                    let context = "\(size) \(page) \(tv ? "TV" : "phone")"
                    XCTAssertFalse(controls.isEmpty, context)
                    for control in controls {
                        let id = control.accessibilityIdentifier ?? "?"
                        if page.playing && control is PadButton {
                            XCTAssertGreaterThan(control.frame.minX, size.width / 2, context + " " + id)
                        }
                        XCTAssertTrue(v.bounds.contains(control.frame), "\(context) \(id)")
                        for other in controls where other !== control {
                            XCTAssertFalse(other.frame.contains(control.center),
                                           "\(context) \(id) covered by \(other.accessibilityIdentifier ?? "?")")
                        }
                    }
                }
            }
        }
    }
}

extension ControlTests {
    private func visibleLabel(_ id: String, _ view: TouchControllerView) -> String? {
        view.subviews.first { !$0.isHidden && $0.accessibilityIdentifier == "pad." + id }?.accessibilityLabel
    }

    func testMundiBlockAndPowerSelection() throws {
        XCTAssertEqual(MemoryLayout<BFStatus>.stride, 112)
        for tv in [false, true] {
            let v = make(tv: tv)
            var s = BFStatus()
            s.screen = GamePage.soldier.rawValue
            s.controls = 1 | 2 | 16 | 64
            s.primaryAction = TouchAction.slash.rawValue
            s.reloadAction = TouchAction.block.rawValue
            s.secondaryAction = TouchAction.saberThrow.rawValue
            s.nextAction = TouchAction.pull.rawValue
            v.update(s)
            v.layoutIfNeeded()
            XCTAssertEqual(visibleLabel("reload", v), "Block")
            XCTAssertEqual(visibleLabel("fire", v), "Slash")
            XCTAssertEqual(visibleLabel("secondary", v), "Throw lightsaber")
            XCTAssertNil(visibleLabel("swap", v))
            XCTAssertNil(visibleLabel("zoom", v))
            let guardFinger = try down("pad.reload", v)
            XCTAssertEqual(v.read().held, 1 << 5)
            v.touchesEnded([guardFinger], with: nil)
            XCTAssertEqual(v.read().held, 0)
            let p = try position("pad.secondary", v)
            try tap("swapAlt", v)
            XCTAssertEqual(v.read().tapped, 1 << 15)
            let old = s
            s.secondaryAction = TouchAction.pull.rawValue
            s.nextAction = TouchAction.saberThrow.rawValue
            XCTAssertFalse(s.sameControls(as: old))
            v.update(s)
            v.layoutIfNeeded()
            XCTAssertEqual(visibleLabel("secondary", v), "Force Pull")
            XCTAssertEqual(visibleLabel("swapAlt", v), "Switch to Throw lightsaber")
            XCTAssertEqual(try position("pad.secondary", v), p)
            s.nextAction = 0
            v.update(s)
            v.layoutIfNeeded()
            XCTAssertNil(visibleLabel("swapAlt", v))
            try tap("options", v)
            XCTAssertNil(visibleLabel("swapAlt", v))
        }
    }

    func testPassengerAndSeatHandoff() throws {
        let v = make(.vehicle)
        var s = BFStatus()
        s.screen = GamePage.vehicle.rawValue
        s.controls = 7
        s.controlSeat = 256
        s.primaryAction = TouchAction.cannon.rawValue
        s.useAction = TouchAction.exit.rawValue
        v.update(s)
        v.layoutIfNeeded()
        XCTAssertNil(visibleLabel("secondary", v))
        XCTAssertNil(visibleLabel("previousSeat", v))
        XCTAssertNil(visibleLabel("sprint", v))
        let finger = try down("pad.fire", v)
        s.controlSeat += 1
        s.controls = 1
        v.update(s)
        v.layoutIfNeeded()
        XCTAssertEqual(v.read().held, 0)
        XCTAssertEqual(v.read().tapped, 0)
        v.touchesEnded([finger], with: nil)
        s.primaryAction = 0
        v.update(s)
        v.layoutIfNeeded()
        XCTAssertNil(visibleLabel("fire", v))
        XCTAssertNil(visibleLabel("swap", v))
        XCTAssertFalse(v.subviews.contains { !$0.isHidden && $0.accessibilityIdentifier == "stick.move" })
        XCTAssertEqual(visibleLabel("use", v), "Exit")
    }
}

extension ControlTests {
    func testDetpackChangeRequiresFreshPress() throws {
        let v = make()
        var s = BFStatus()
        s.screen = GamePage.soldier.rawValue
        s.controls = 7 | (UInt32(TouchAction.repair.rawValue) << 8)
        s.primaryAction = TouchAction.fire.rawValue
        s.secondaryAction = TouchAction.detpack.rawValue
        s.nextAction = TouchAction.supply.rawValue
        s.useAction = TouchAction.changeClass.rawValue
        v.update(s)
        v.layoutIfNeeded()
        XCTAssertEqual(visibleLabel("use", v), "Change class")
        XCTAssertEqual(visibleLabel("swap", v), "Switch to Repair")
        XCTAssertNil(visibleLabel("swapAlt", v))
        let finger = try down("pad.secondary", v)
        XCTAssertEqual(v.read().held, 1 << 8)
        s.secondaryAction = TouchAction.detonate.rawValue
        v.update(s)
        v.layoutIfNeeded()
        XCTAssertEqual(visibleLabel("secondary", v), "Detonate")
        XCTAssertEqual(v.read().held, 0)
        v.touchesEnded([finger], with: nil)
        try tap("options", v)
        XCTAssertEqual(visibleLabel("swapAlt", v), "Switch to Supply")
        XCTAssertNil(visibleLabel("follow", v))
    }

    func testDroidekaAndFlightTransitions() throws {
        let v = make()
        var s = BFStatus()
        s.screen = GamePage.soldier.rawValue
        s.controls = 3
        s.primaryAction = TouchAction.fire.rawValue
        s.secondaryAction = TouchAction.shieldOn.rawValue
        s.stanceAction = TouchAction.roll.rawValue
        v.update(s)
        v.layoutIfNeeded()
        XCTAssertEqual(visibleLabel("secondary", v), "Shield on")
        XCTAssertEqual(visibleLabel("stance", v), "Roll")
        XCTAssertNil(visibleLabel("reload", v))
        s.stanceAction = TouchAction.deploy.rawValue
        s.primaryAction = 0
        s.secondaryAction = 0
        v.update(s)
        v.layoutIfNeeded()
        XCTAssertEqual(visibleLabel("stance", v), "Deploy")
        XCTAssertNil(visibleLabel("secondary", v))
        s.screen = GamePage.flight.rawValue
        s.controls = 1
        s.flags = 8192
        s.jumpAction = TouchAction.takeOff.rawValue
        s.useAction = TouchAction.exit.rawValue
        v.update(s)
        v.layoutIfNeeded()
        XCTAssertNil(visibleLabel("fire", v))
        XCTAssertEqual(visibleLabel("jump", v), "Take off")
        s.flags = 32768
        s.controls = 1 | 2 | 16 | 32
        s.primaryAction = TouchAction.cannon.rawValue
        s.secondaryAction = TouchAction.torpedo.rawValue
        s.reloadAction = TouchAction.lock.rawValue
        s.jumpAction = 0
        s.useAction = 0
        v.update(s)
        v.layoutIfNeeded()
        XCTAssertEqual(visibleLabel("reload", v), "Lock")
        XCTAssertEqual(visibleLabel("secondary", v), "Torpedo")
        XCTAssertNil(visibleLabel("jump", v))
        XCTAssertNil(visibleLabel("use", v))
        XCTAssertNil(visibleLabel("swap", v))
    }
}
