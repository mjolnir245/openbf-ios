import GameController

/// Listens between display frames so a quick press and release still reaches
/// the next tick. Keep the physical buttons until we know which screen owns them.
@MainActor
final class Gamepad {
    private enum Key: Hashable {
        case a, b, x, y, lb, rb, lt, rt, l3, r3, menu, options, up, down, left, right
        case stickUp, stickDown, stickLeft, stickRight
    }

    private(set) var controller: GCController?
    private var held = Set<Key>()
    private var tapped = Set<Key>()
    private var blocked = Set<Key>()
    private var move = SIMD2<Float>.zero
    private var aim = SIMD2<Float>.zero

    func attach(_ next: GCController?) {
        controller?.extendedGamepad?.valueChangedHandler = nil
        controller = next
        next?.handlerQueue = .main
        reset()
        next?.extendedGamepad?.valueChangedHandler = { [weak self] pad, _ in
            MainActor.assumeIsolated {
                guard let self, self.controller?.extendedGamepad === pad else { return }
                self.sample(pad)
            }
        }
    }

    // A held confirm must not also deploy, jump or resume on the next screen.
    func reset() {
        held.removeAll()
        tapped.removeAll()
        blocked.removeAll()
        move = .zero
        aim = .zero
        if let pad = controller?.extendedGamepad {
            sample(pad)
            blocked = held
            held.removeAll()
            tapped.removeAll()
        }
    }

    private func stick(_ pad: GCControllerDirectionPad) -> SIMD2<Float> {
        let v = SIMD2(pad.xAxis.value, pad.yAxis.value)
        let radius = hypot(v.x, v.y)
        let deadZone: Float = 0.14
        guard radius > deadZone else { return .zero }
        return v * ((min(radius, 1) - deadZone) / ((1 - deadZone) * radius))
    }

    private func sample(_ p: GCExtendedGamepad) {
        move = stick(p.leftThumbstick)
        aim = stick(p.rightThumbstick)
        var down = Set<Key>()
        func add(_ key: Key, _ button: GCControllerButtonInput?) {
            if button?.isPressed == true { down.insert(key) }
        }
        add(.a, p.buttonA); add(.b, p.buttonB); add(.x, p.buttonX); add(.y, p.buttonY)
        add(.lb, p.leftShoulder); add(.rb, p.rightShoulder)
        add(.lt, p.leftTrigger); add(.rt, p.rightTrigger)
        add(.l3, p.leftThumbstickButton); add(.r3, p.rightThumbstickButton)
        add(.menu, p.buttonMenu); add(.options, p.buttonOptions)
        add(.up, p.dpad.up); add(.down, p.dpad.down)
        add(.left, p.dpad.left); add(.right, p.dpad.right)
        if move.y > 0.55 { down.insert(.stickUp) }
        if move.y < -0.55 { down.insert(.stickDown) }
        if move.x < -0.55 { down.insert(.stickLeft) }
        if move.x > 0.55 { down.insert(.stickRight) }
        blocked.formIntersection(down)
        down.subtract(blocked)
        tapped.formUnion(down.subtracting(held))
        held = down
    }

    private func command(_ key: Key, page: GamePage, hero: Bool) -> Command? {
        if key == .options { return .toggleUI }
        if key == .menu { return page == .title ? .confirm : .pause }
        if page.playing {
            switch key {
            case .a: return .jump
            case .b: return page == .flight ? .stunt : page == .vehicle ? .previousSeat : .stance
            case .x: return page == .flight ? .reverse : .reload
            case .y: return .use
            case .lt: return .secondary
            case .rt: return .fire
            case .lb: return page == .soldier ? .swapAlt : .sprint
            case .rb: return .swap
            case .l3: return .sprint
            case .r3: return .zoom
            case .up: return .view
            case .down: return .score
            case .left: return hero ? .acceptHero : .zoom
            case .right: return hero ? .declineHero : .follow
            default: return nil
            }
        }
        switch key {
        case .a: return .confirm
        case .b: return .back
        case .x: return page == .title ? .quick : page == .map ? .hints : .square
        case .y: return page == .profile ? .symbols : page == .map ? .details : .back
        case .lb: return page.deploying ? .previousClass : .prevPage
        case .rb: return page.deploying ? .nextClass : .nextPage
        case .lt: return .objective
        case .rt: return .shop
        case .up, .stickUp: return page == .unit ? .previousClass : .up
        case .down, .stickDown: return page == .unit ? .nextClass : .down
        case .left, .stickLeft: return page == .unit ? .previousClass : .left
        case .right, .stickRight: return page == .unit ? .nextClass : .right
        default: return nil
        }
    }

    /// Merge each stick independently, allowing an explicitly shown touch
    /// overlay to handle one stick while the controller handles the other.
    func merge(into input: inout BFInput, page: GamePage, hero: Bool, invertFlight: Bool,
               sensitivity: Float) -> (toggle: Bool, quick: Bool) {
        guard let pad = controller?.extendedGamepad else { return (false, false) }
        sample(pad)
        defer { tapped.removeAll() }
        for key in held {
            guard let c = command(key, page: page, hero: hero) else { continue }
            input.held |= c.pad(page)
            input.heldMenu |= c.menu(page)
        }
        for key in tapped {
            guard let c = command(key, page: page, hero: hero) else { continue }
            input.tapped |= c.pad(page)
            input.tappedMenu |= c.menu(page)

        }
        if page.playing {
            if move != .zero {
                input.moveX = move.x
                input.moveY = move.y
            }
            if aim != .zero {
                input.aimX = aim.x * sensitivity
                input.aimY = aim.y * sensitivity * (page == .flight && invertFlight ? -1 : 1)
            }
        }
        return (tapped.contains(.options), page == .title && tapped.contains(.x))
    }
}
