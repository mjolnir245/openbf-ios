import UIKit
import GameController

/// Every finger keeps its original job until it lifts. Sliding a thumb past
/// another button must never trigger that action or interrupt a held direction.
final class TouchControllerView: UIView {
    private enum Job {
        case move, look, press(Command), pointer
    }
    private struct Contact {
        let job: Job
        let origin: CGPoint
        var last: CGPoint
        var dragged = false
    }
    private var contacts = [ObjectIdentifier: Contact]()
    private var pending = BFInput()
    private let gamepad = Gamepad()
    private(set) var touchUIVisible = true

    func useControllers(_ available: [GCController]) {
        let supported = available.filter { $0.extendedGamepad != nil }
        if let active = gamepad.controller, supported.contains(where: { $0 === active }) { return }
        let next = supported.first
        guard gamepad.controller !== next else { return }
        gamepad.attach(next)
        showTouchUI(next == nil)
    }

    private func showTouchUI(_ show: Bool) {
        cancelTouches()
        touchUIVisible = show
        help = false
        more = false
        setNeedsLayout()
    }

    private var move = CGPoint.zero, aim = CGPoint.zero
    private var fullForwardSince: TimeInterval?
    var inputTime: () -> TimeInterval = { CACurrentMediaTime() }
    private var state = BFStatus()
    private(set) var page: GamePage = .title
    private(set) var external = false
    var isGuest = false
    private(set) var batterySaver = UserDefaults.standard.object(forKey: "batterySaver") as? Bool ?? true
    private var more = false
    static let matches: [(command: Command, name: String, id: UInt32)] = [
        (.quick, "Mos Eisley • Conquest", 1),
        (.hoth, "Hoth • Conquest", 2),
        (.endor, "Endor • Conquest", 3),
        (.heroes, "Mos Eisley • Hero Assault", 5),
        (.space, "Space Hoth • Assault", 4)
    ]
    var playCue: (MenuCue) -> Void = { _ in }
    private var selection: Int?
    private var help = false
    private var buttons: [Command: PadButton] = [:]
    private let moveStick = StickView()
    private let aimStick = StickView()
    private let deck = DeckView()
    private let flightHUD = FlightReadout()
    private var invertFlight = UserDefaults.standard.bool(forKey: "invertFlightY")
    private let guide = makeControlGuide()
    private let panel = UIView()
    private let explanation = UILabel()
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    private var previousArea = CGRect.zero
    private var speed = UserDefaults.standard.integer(forKey: "turnSpeed")
    private let stickKey = "phoneStick"
    private var combat = CombatFeedback()
    private let shot = UIImpactFeedbackGenerator(style: .light)
    private let grenade = UIImpactFeedbackGenerator(style: .medium)
    private let hit = UIImpactFeedbackGenerator(style: .heavy)
    private var stickAim: Bool {
        page == .flight || (UserDefaults.standard.object(forKey: stickKey) as? Bool ?? false)
    }
    private var sensitivity: CGFloat {
        // Keep the saved turn speed intact when the TV disconnects.
        let base: CGFloat = [1, 1.35, 0.7][speed % 3]
        return external ? base * 0.85 : base
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        isAccessibilityElement = false
        accessibilityIdentifier = "controls"
        deck.isHidden = true
        addSubview(deck)
        addSubview(flightHUD)
        addSubview(moveStick)
        addSubview(aimStick)
        panel.backgroundColor = TouchTheme.dark.withAlphaComponent(0.96)
        panel.layer.cornerRadius = 24
        panel.layer.cornerCurve = .continuous
        panel.layer.borderColor = TouchTheme.ice.withAlphaComponent(0.42).cgColor
        panel.layer.borderWidth = 1
        panel.isUserInteractionEnabled = false
        addSubview(panel)
        addSubview(guide)
        explanation.textColor = TouchTheme.text
        explanation.numberOfLines = 0
        explanation.adjustsFontSizeToFitWidth = true
        explanation.minimumScaleFactor = 0.75
        explanation.textAlignment = .left
        explanation.isUserInteractionEnabled = false
        addSubview(explanation)
        for command in Command.allCases {
            let button = PadButton(command)
            button.activated = { [weak self] in self?.press(command) }
            buttons[command] = button
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func setExternal(_ enabled: Bool) {
        guard enabled != external else { return }
        cancelAll()
        external = enabled
        if enabled { deck.update(state, page: page) }
        deck.isHidden = !enabled
        buttons[.options]?.accessibilityValue = enabled ? "TV connected" : "iPhone"
        more = false
        help = false
        setNeedsLayout()
    }

    func update(_ status: BFStatus) {
        let next = GamePage(rawValue: status.screen) ?? .menu
        let changed = page != next
        let flagsChanged = state.flags ^ status.flags
        let controlsChanged = !state.sameControls(as: status)
        if !changed && controlsChanged && page.playing {
            // Never transfer a held press to a new seat, item or remote.
            let newRole = state.controlSeat != status.controlSeat || (state.controls ^ status.controls) & 128 != 0
            func stale(_ command: Command) -> Bool {
                if !status.offers(command) { return true }
                if newRole && command.pad(page) != 0 { return true }
                if command == .fire && state.weapon != status.weapon { return true }
                if command == .secondary && state.secondarySlot != status.secondarySlot { return true }
                return state.action(command) != status.action(command)
            }
            for (key, contact) in contacts {
                switch contact.job {
                case .press(let command) where stale(command): finish(key, cancelled: true)
                case .move where !status.canMove: finish(key, cancelled: true)
                default: break
                }
            }
            for command in Command.allCases where stale(command) && state.offers(command) {
                pending.tapped &= ~command.pad(page)
            }
            if !status.canBoost { fullForwardSince = nil }
        }
        let meterChanged = state.clip != status.clip || state.reserve != status.reserve ||
            state.secondary != status.secondary || state.health != status.health ||
            flagsChanged & (16 | 1024) != 0
        switch combat.event(from: state, to: status, now: CACurrentMediaTime()) {
        case .hit: hit.impactOccurred(intensity: 0.95)
        case .grenade, .boost, .launch: grenade.impactOccurred(intensity: 0.8)
        case .shot: shot.impactOccurred(intensity: 0.5)
        case nil: break
        }
        state = status
        flightHUD.update(status)
        if changed {
            cancelAll(keepingMovement: page.playing && next.playing)
            fullForwardSince = nil
            more = false
            help = false
            selection = nil
            page = next
            accessibilityValue = next.title
            setNeedsLayout()
        }
        if external && (changed || meterChanged || controlsChanged) { deck.update(status, page: page) }
        if changed || controlsChanged || flagsChanged & (1 | 2048 | 8192) != 0 { setNeedsLayout() }
        if !status.contextual, flagsChanged & 32 != 0, let stance = buttons[.stance], !stance.isHidden {
            stance.configure(page, flags: state.flags, kind: .round, external: external)
        }
        buttons[.view]?.marked = status.flags & 4 != 0
        buttons[.zoom]?.marked = status.flags & 8 != 0
        buttons[.reload]?.marked = status.flags & 16 != 0 && status.action(.reload) != .block
        buttons[.stance]?.marked = status.flags & 32 != 0
        buttons[.sprint]?.marked = status.flags & (128 | 16384) != 0
        buttons[.score]?.marked = status.flags & 256 != 0
    }

    func cancelAll(keepingMovement: Bool = false) {
        gamepad.reset()
        cancelTouches(keepingMovement: keepingMovement)
    }

    private func cancelTouches(keepingMovement: Bool = false) {
        if keepingMovement {
            contacts = contacts.filter { if case .move = $0.value.job { return true }; return false }
        } else {
            contacts.removeAll()
            move = .zero
            fullForwardSince = nil
            moveStick.reset()
        }
        buttons.values.forEach { $0.pressed = false }
        aim = .zero
        aimStick.reset()
        pending = BFInput()
        pending.flags = 2
    }

    func read() -> BFInput {
        var input = pending
        pending = BFInput()
        for c in contacts.values {
            if case .press(let button) = c.job {
                input.held |= button.pad(page)
                input.heldMenu |= button.menu(page)
            }
        }
        // Sample even when the thumb stays still and UIKit sends no move events.
        if let start = fullForwardSince, inputTime() - start >= 1 {
            input.held |= Command.sprint.pad(page)
        }
        input.moveX = Float(move.x)
        input.moveY = -Float(move.y)
        input.aimX = Float(aim.x)
        input.aimY = page == .flight && invertFlight ? Float(aim.y) : -Float(aim.y)
        let actions = gamepad.merge(into: &input, page: page, hero: state.flags & 1 != 0,
                         invertFlight: invertFlight, sensitivity: Float(sensitivity))
        if actions.quick && selection == nil {
            press(.quick)
            return BFInput()
        }
        if let current = selection {
            let taps = input.tappedMenu
            func tapped(_ c: Command) -> Bool { taps & c.menu(.title) != 0 }
            var result = BFInput()
            if tapped(.back) {
                playCue(.cancel)
                selection = nil
            } else if tapped(.up) || tapped(.left) {
                playCue(.select)
                selection = (current + Self.matches.count - 1) % Self.matches.count
            } else if tapped(.down) || tapped(.right) {
                playCue(.select)
                selection = (current + 1) % Self.matches.count
            } else if tapped(.confirm) {
                playCue(.accept)
                result.quickMatch = Self.matches[current].id
                selection = nil
            }
            if selection == nil { cancelAll() }
            if selection != current { setNeedsLayout() }
            return result
        }
        if actions.toggle { press(.toggleUI) }
        // Boost needs forward thrust. A deliberate brake always takes priority.
        if page == .flight && input.held & Command.sprint.pad(page) != 0 && input.moveY >= 0 {
            input.moveY = 1
        }
        return input
    }

    private func press(_ command: Command) {
        guard !page.playing || state.offers(command) else { return }
        switch command {
        case .toggleUI:
            playCue(touchUIVisible ? .exit : .accept)
            showTouchUI(!touchUIVisible)
        case .help, .closeHelp:
            playCue(help ? .exit : .accept)
            help.toggle()
            more = false
            cancelAll(keepingMovement: page.playing)
            setNeedsLayout()
        case .options, .returnPad:
            playCue(more ? .exit : .accept)
            more.toggle()
            cancelAll(keepingMovement: page.playing)
            setNeedsLayout()
        case .batterySaver:
            playCue(.select)
            batterySaver.toggle()
            UserDefaults.standard.set(batterySaver, forKey: "batterySaver")
            setNeedsLayout()
        case .aimMode:
            playCue(.select)
            UserDefaults.standard.set(!stickAim, forKey: stickKey)
            cancelAll(keepingMovement: page.playing)
            setNeedsLayout()
        case .invertFlight:
            playCue(.select)
            invertFlight.toggle()
            UserDefaults.standard.set(invertFlight, forKey: "invertFlightY")
            setNeedsLayout()
        case .aimSpeed:
            playCue(.select)
            speed = (speed + 1) % 3
            UserDefaults.standard.set(speed, forKey: "turnSpeed")
            setNeedsLayout()
        case .quick, .hoth, .endor, .heroes, .space:
            cancelAll()
            help = false
            playCue(selection == nil ? .accept : .select)
            selection = Self.matches.firstIndex { $0.command == command }
            setNeedsLayout()
        default:
            pending.tapped |= command.pad(page)
            pending.tappedMenu |= command.menu(page)
            if more { playCue(.accept); more = false; setNeedsLayout() }
        }
        if command == .fire || command == .secondary {
            if page == .vehicle || (page == .soldier && command == .secondary && state.flags & 2048 == 0) {
                feedback.impactOccurred(intensity: 0.45)
            }
        } else if external && !page.playing {
            feedback.impactOccurred(intensity: 0.45)
        }
    }

    private func button(at point: CGPoint) -> Command? {
        var nearest: (CGFloat, Command)?
        for (command, button) in buttons where !button.isHidden {
            let f = button.frame
            guard f.insetBy(dx: min(-3, (f.width - 44) / 2),
                            dy: min(-3, (f.height - 44) / 2)).contains(point) else { continue }
            let d = hypot(point.x - f.midX, point.y - f.midY)
            if nearest == nil || d < nearest!.0 { nearest = (d, command) }
        }
        return nearest?.1
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let key = ObjectIdentifier(touch)
            let p = touch.location(in: self)
            if let command = button(at: p) {
                guard selection != nil || touchUIVisible || command == .toggleUI else { continue }
                guard !contacts.values.contains(where: {
                    if case .press(let other) = $0.job { return command == other }
                    return false
                }) else { continue }
                contacts[key] = Contact(job: .press(command), origin: p, last: p)
                buttons[command]?.pressed = true
                press(command)
            } else if selection != nil || !touchUIVisible {
                continue
            } else if help || more {
                if !panel.frame.contains(p) { press(help ? .closeHelp : .returnPad) }
            } else if page.playing {
                let left = state.canMove && p.x < bounds.width * 0.42
                let inUse = contacts.values.contains { c in
                    if case .move = c.job { return left }
                    if case .look = c.job { return !left }
                    return false
                }
                guard !inUse else { continue }
                let stick = left ? moveStick : aimStick
                let inRing = stick.frame.insetBy(dx: -10, dy: -10).contains(p)
                let anchor = inRing && (left || stickAim) ? stick.center : p
                contacts[key] = Contact(job: left ? .move : .look, origin: anchor, last: p)
                updatePosition(key, at: p)
            } else if !external || page == .loading || page == .movie {
                contacts[key] = Contact(job: .pointer, origin: p, last: p)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { updatePosition(ObjectIdentifier(touch), at: touch.location(in: self)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let key = ObjectIdentifier(touch)
            updatePosition(key, at: touch.location(in: self))
            finish(key, cancelled: false)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { finish(ObjectIdentifier(touch), cancelled: true) }
    }

    private func finish(_ key: ObjectIdentifier, cancelled: Bool) {
        guard let c = contacts.removeValue(forKey: key) else { return }
        switch c.job {
        case .move:
            fullForwardSince = nil
            move = .zero
            moveStick.reset()
        case .look:
            aim = .zero
            aimStick.reset()
        case .press(let button):
            buttons[button]?.pressed = false
            if steers(button) && !looking { aim = .zero }
            if cancelled {
                pending.tapped &= ~button.pad(page)
                pending.tappedMenu &= ~button.menu(page)
                pending.quickMatch = 0
            }
        case .pointer:
            if !cancelled && !c.dragged {
                if page == .title || page == .loading || page == .movie {
                    pending.tappedMenu |= Command.confirm.menu(page)
                } else {
                    pointer(c.last)
                    pending.flags |= 1
                }
            }
        }
    }

    private func steers(_ button: Command) -> Bool {
        button == .fire || (page == .flight && (button == .secondary || button == .sprint))
    }

    private var looking: Bool {
        contacts.values.contains { if case .look = $0.job { return true }; return false }
    }

    private func pointer(_ p: CGPoint) {
        pending.pointerX = Float(p.x / max(bounds.width, 1))
        pending.pointerY = Float(p.y / max(bounds.height, 1))
    }

    private func updatePosition(_ key: ObjectIdentifier, at p: CGPoint) {
        guard var c = contacts[key] else { return }
        let offset = CGPoint(x: p.x - c.origin.x, y: p.y - c.origin.y)
        let distance = hypot(offset.x, offset.y)
        let dx = p.x - c.last.x, dy = p.y - c.last.y
        c.dragged = c.dragged || distance > 8
        c.last = p
        contacts[key] = c

        func direction(_ stick: StickView) -> CGPoint {
            let scaled = min(1, distance / max(1, stick.radius))
            let strength = max(0, scaled - 0.09) / 0.91
            let amount = strength / max(distance, 0.01)
            return CGPoint(x: amount * offset.x, y: amount * offset.y)
        }
        func turn(_ source: CGPoint) {
            let zoom = state.flags & 8 != 0
            if stickAim {
                let length = hypot(source.x, source.y)
                let amount = sensitivity * (0.38 + 0.62 * length)
                aim = CGPoint(x: source.x * amount, y: source.y * amount)
            } else {
                let scale = (zoom ? 1.65 : 3.65) * sensitivity / max(1, bounds.height)
                pending.yaw += Float(dx * scale)
                pending.pitch -= Float(dy * scale)
            }
        }
        switch c.job {
        case .move:
            move = direction(moveStick)
            // Require full deflection, with a little room for thumb drift.
            if state.canBoost && page == .soldier && distance >= moveStick.radius && -move.y >= 0.95 {
                if fullForwardSince == nil { fullForwardSince = inputTime() }
            } else {
                fullForwardSince = nil
            }
            moveStick.show(origin: c.origin, direction: move)
        case .look:
            let dir = direction(aimStick)
            turn(dir)
            aimStick.show(origin: c.origin, direction: dir)
        case .press(let button) where steers(button) && !looking:
            turn(direction(aimStick))
        case .pointer where c.dragged:
            pointer(p)
            pending.scroll += Float(dy / 32)
        default: break
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = bounds.inset(by: safeAreaInsets)
        if area != previousArea {
            previousArea = area
            cancelAll()
        }
        deck.frame = bounds
        buttons.values.forEach { $0.isHidden = true }
        moveStick.isHidden = true
        aimStick.isHidden = true
        guide.isHidden = true
        panel.isHidden = true
        explanation.isHidden = true
        guard area.width > 0, area.height > 0 else { return }
        let layout = ControlGeometry(area)
        let hudSize = layout.size(286, 60)
        flightHUD.frame = CGRect(x: area.minX + 14 * layout.k, y: area.minY + (external ? 76 : 12) * layout.k,
                                 width: hudSize.width, height: hudSize.height)
        if gamepad.controller != nil && selection == nil {
            // Keep the radar and the lower-left health display unobstructed.
            let position = page.playing && !more && !help
                ? layout.bottom(touchUIVisible ? -330 : -32, 37) : layout.top(-32, 98)
            place(.toggleUI, at: position, size: CGSize(width: 32, height: 32), kind: .icon,
                  title: touchUIVisible ? "Hide touch controls" : "Show touch controls")
            buttons[.toggleUI]?.marked = touchUIVisible
            buttons[.toggleUI]?.accessibilityValue = page.title
        }
        if let selection {
            layoutPicker(layout, selection)
        } else if !touchUIVisible {
            accessibilityElements = [buttons[.toggleUI]].compactMap { $0 }
            return
        } else if help {
            layoutHelp(layout)
        } else if more {
            layoutMore(layout)
        } else if page.playing {
            layoutField(layout)
            if state.flags & 1 != 0 {
                place(.acceptHero, at: layout.top(-303, 104), size: layout.size(117, 44), kind: .primary)
                place(.declineHero, at: layout.top(-181, 104), size: layout.size(110, 44), kind: .wide)
            }
        } else {
            layoutMenu(layout)
        }
        let visible = subviews.filter { !$0.isHidden && $0.isAccessibilityElement }
        accessibilityElements = visible.sorted { a, b in
            a.frame.minY == b.frame.minY ? a.frame.minX < b.frame.minX : a.frame.minY < b.frame.minY
        }
    }

    private func place(_ c: Command, at p: CGPoint, size: CGSize, kind: PadButton.Kind, title: String? = nil) {
        guard let b = buttons[c], !page.playing || state.offers(c) else { return }
        b.accessibilityTraits = .button
        b.isHidden = false
        b.frame = CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2,
                         width: size.width, height: size.height)
        let action = page.playing ? state.action(c) : nil
        var caption = title
        if (c == .swapAlt || c == .swap), let action {
            caption = action == .fire ? "Swap" : "To " + action.title
        }
        if page == .vehicle {
            switch c {
            case .follow: caption = "Pile in"
            case .ease: caption = "Get out"
            case .hold: caption = "Steady"
            case .advance: caption = "All clear"
            default: break
            }
        }
        if c == .confirm {
            b.accessibilityValue = page == .unit ? state.selectedClass : nil
        }
        if c == .swap && page != .soldier && state.contextual && state.offers(.previousSeat) { caption = "Next seat" }
        b.configure(page, flags: state.flags, kind: kind, external: external, title: caption, action: action)
    }

    private func circle(_ c: Command, _ p: CGPoint, _ diameter: CGFloat, _ kind: PadButton.Kind = .round) {
        place(c, at: p, size: CGSize(width: diameter, height: diameter), kind: kind)
    }
}

private struct ControlGeometry {
    let rect: CGRect
    let k: CGFloat
    init(_ rect: CGRect) {
        self.rect = rect
        k = min(1.12, rect.width / 802, rect.height / 414)
    }
    func top(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
        CGPoint(x: dx >= 0 ? rect.minX + k * dx : rect.maxX + k * dx, y: rect.minY + k * dy)
    }
    func bottom(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
        CGPoint(x: top(dx, 0).x, y: rect.maxY - k * dy)
    }
    func center(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
        CGPoint(x: rect.midX + k * dx, y: rect.midY + k * dy)
    }
    func size(_ w: CGFloat, _ h: CGFloat) -> CGSize { CGSize(width: w * k, height: h * k) }
}

private extension TouchControllerView {
    func utility(_ command: Command, _ p: CGPoint, _ k: CGFloat) {
        place(command, at: p, size: CGSize(width: 57 * k, height: 47 * k), kind: .utility)
    }

    func layoutField(_ l: ControlGeometry) {
        let k = l.k
        // Keep the lower-left health and ammo display and upper-right radar clear.
        moveStick.configure(page == .flight ? "POWER" : "MOVE", center: l.bottom(174, 91), diameter: 128 * k, external: external)
        for contact in contacts.values {
            if case .move = contact.job { moveStick.show(origin: contact.origin, direction: move) }
        }
        moveStick.isHidden = !state.canMove
        aimStick.configure(page == .flight ? "STEER" : stickAim ? "AIM" : "SWIPE", center: l.bottom(-176, 130),
                           diameter: (stickAim ? 122 : 95) * k, external: external)
        utility(.options, l.top(-183, 36), k)
        utility(.score, l.top(-248, 36), k)
        utility(.view, l.top(-313, 36), k)
        utility(.pause, l.top(-118, 36), k)
        if page == .flight {
            circle(.sprint, l.bottom(-215, 224), 62 * k)
            if state.flags & 8192 != 0 { circle(.use, l.bottom(-289, 224), 60 * k) }
        } else {
            if page == .vehicle { circle(.sprint, l.bottom(-289, 224), 61 * k) }
            circle(.use, l.bottom(-213, 224), 60 * k)
        }
        circle(.fire, l.bottom(-52, 132), 84 * k, .trigger)
        circle(.secondary, l.bottom(-50, 225), 69 * k)
        circle(.zoom, l.bottom(-137, 224), 57 * k)
        if state.contextual && (page == .flight || page == .vehicle) {
            circle(.reload, l.bottom(-289, 224), 58 * k)
        }
        if page == .flight && state.flags & 8192 != 0 {
            place(.jump, at: l.bottom(-69, 41), size: l.size(126, 56), kind: .primary)
            return
        }
        circle(.jump, l.bottom(-41, 44), 64 * k)
        circle(page == .flight ? .stunt : page == .vehicle ? .previousSeat : .stance, l.bottom(-115, 37), 59 * k)
        circle(state.powerShortcut ? .swapAlt : .swap, l.bottom(-188, 36), 58 * k)
        if page == .soldier { circle(.reload, l.bottom(-260, 48), 59 * k) }
        if page == .flight { circle(.reverse, l.bottom(-260, 48), 59 * k) }
    }

    func flightSetting(_ l: ControlGeometry, at position: CGPoint) {
        place(.invertFlight, at: position, size: l.size(208, 49), kind: .wide,
              title: invertFlight ? "Flight Y • Inverted" : "Flight Y • Normal")
        buttons[.invertFlight]?.marked = invertFlight
    }

    func layoutMenu(_ l: ControlGeometry) {
        let k = l.k
        if page == .title {
            utility(.help, l.top(36, 38), k)
            place(.heroes, at: l.bottom(271, 41), size: l.size(180, 50), kind: .wide)
            place(.space, at: l.bottom(463, 41), size: l.size(180, 50), kind: .wide)
            if external {
                place(.confirm, at: l.center(0, -26), size: l.size(210, 68), kind: .primary)
                for (i, c) in [Command.quick, .hoth, .endor].enumerated() {
                    place(c, at: l.center(CGFloat(i - 1) * 174, 84), size: l.size(160, 54), kind: .wide)
                }
            } else {
                place(.quick, at: l.bottom(85, 41), size: l.size(151, 50), kind: .wide, title: "Quick play")
                place(.confirm, at: l.bottom(-70, 41), size: l.size(120, 50), kind: .primary)
            }
            return
        }
        if page == .loading || page == .movie || page == .message {
            place(.confirm, at: l.bottom(-78, 41), size: l.size(136, 50), kind: .wide)
            return
        }
        if page.deploying || page == .waiting || page == .pause {
            if page == .pause {
                flightSetting(l, at: l.top(-252, 38))
                place(.pause, at: l.top(-74, 38), size: l.size(125, 50), kind: .wide)
            } else {
                utility(.pause, l.top(-34, 36), k)
            }
        }
        if page == .waiting { return }
        if page == .unit {
            place(.previousClass, at: l.bottom(66, 119), size: l.size(110, 48), kind: .wide)
            place(.nextClass, at: l.bottom(66, 56), size: l.size(110, 48), kind: .wide)
        } else if !external && (page == .menu || page == .missions) {
            // Lists can occupy the full left side of the screen. Keep navigation
            // in the footer, below the list, so its rows remain directly tappable.
            for (i, command) in [Command.left, .up, .down, .right].enumerated() {
                circle(command, l.bottom(35 + 53 * CGFloat(i), 44), 47 * k, .direction)
            }
        } else {
            let step: CGFloat = external ? 68 : 47
            let origin = external ? l.bottom(166, 166)
                : page == .post ? l.center(-40, 105) : l.bottom(77, 88)
            for (command, x, y) in [(Command.up, 0, -1), (.down, 0, 1), (.left, -1, 0), (.right, 1, 0)] {
                let p = CGPoint(x: origin.x + step * CGFloat(x) * k, y: origin.y + step * CGFloat(y) * k)
                circle(command, p, (external ? 62 : 44) * k, .direction)
            }
        }
        if external {
            place(.confirm, at: l.bottom(-106, 173), size: l.size(157, 76), kind: .primary)
            if page != .side && page != .post {
                circle(.back, l.bottom(-218, 113), 84 * k, .round)
            }
        } else {
            place(.confirm, at: l.bottom(-70, 48), size: l.size(119, 52), kind: .primary)
            if page != .side && page != .post {
                let back = page == .missions ? l.bottom(-196, 48) : l.bottom(-66, 113)
                place(.back, at: back, size: l.size(111, 46), kind: .wide)
            }
        }
        if !page.deploying {
            utility(.options, l.top(35, 36), k)
            if page == .missions {
                utility(.prevPage, l.top(100, 36), k)
                utility(.nextPage, l.top(165, 36), k)
            }
            if page == .results { utility(.square, l.top(-36, 35), k) }
            if page == .map {
                utility(.hints, l.top(104, 36), k)
                utility(.details, l.top(171, 36), k)
            }
        }
    }

    func layoutMore(_ l: ControlGeometry) {
        panel.isHidden = false
        // Keep shortcuts on their native screens. More only adds missing actions.
        var actions: [Command]
        switch page {
        case .soldier:
            actions = [.swapAlt, .objective, .follow, .hold, .ease, .advance]
        case .vehicle where state.contextual:
            actions = [.follow, .ease, .hold, .advance]
        case .flight:
            actions = state.flags & 8192 == 0 ? [.previousSeat, .use] : [.previousSeat, .swap]
        case .profile:
            actions = [.square, .symbols]
        default:
            actions = []
        }
        if page.playing {
            actions = actions.filter { state.offers($0) && !($0 == .swapAlt && state.powerShortcut) }
        }
        let columns = 3
        let rows = (actions.count + columns - 1) / columns
        let footer = CGFloat(rows) * 36 + 35
        let h = (footer * 2 + 96) * l.k
        panel.frame = CGRect(x: l.rect.midX - 264 * l.k, y: l.rect.midY - h / 2,
                             width: 528 * l.k, height: h)
        for (i, command) in actions.enumerated() {
            let row = i / columns
            let count = min(columns, actions.count - row * columns)
            let x = (CGFloat(i % columns) - CGFloat(count - 1) / 2) * 158
            let y = -footer + CGFloat(row) * 72
            place(command, at: l.center(x, y), size: l.size(148, 57), kind: .utility)
        }
        let settings = footer - 70
        if page == .flight {
            flightSetting(l, at: l.center(-124, settings))
        } else {
            place(.aimMode, at: l.center(-124, settings), size: l.size(200, 49), kind: .wide,
                  title: stickAim ? "Aim • Stick" : "Aim • Swipe")
        }
        place(.aimSpeed, at: l.center(124, settings), size: l.size(200, 49), kind: .wide,
              title: "Turn • " + ["Normal", "Fast", "Slow"][speed % 3])
        if !isGuest {
            place(.batterySaver, at: l.center(0, footer), size: l.size(204, 49), kind: .wide,
                  title: batterySaver ? "Battery Saver • On" : "Battery Saver • Off")
            buttons[.batterySaver]?.marked = batterySaver
        }
        let offset: CGFloat = isGuest ? 124 : 178
        let width: CGFloat = isGuest ? 200 : 130
        place(.help, at: l.center(-offset, footer), size: l.size(width, 49), kind: .wide)
        place(.returnPad, at: l.center(offset, footer), size: l.size(width, 49), kind: .primary)
    }

    func layoutPicker(_ l: ControlGeometry, _ selected: Int) {
        panel.isHidden = false
        panel.bounds.size = l.size(590, 390)
        panel.center = l.center(0, 0)
        explanation.isHidden = false
        explanation.textAlignment = .center
        explanation.font = TouchTheme.font(20 * l.k, weight: .semibold)
        explanation.bounds.size = l.size(540, 36)
        explanation.center = l.center(0, -166)
        explanation.text = "Choose a map"
        for (i, match) in Self.matches.enumerated() {
            place(match.command, at: l.center(0, CGFloat(i - 2) * 54 - 12),
                  size: l.size(490, 48), kind: i == selected ? .primary : .wide,
                  title: match.name)
            buttons[match.command]?.accessibilityTraits = i == selected ? [.button, .selected] : .button
        }
        place(.back, at: l.center(-171, 153), size: l.size(148, 50), kind: .wide, title: "Cancel")
        place(.confirm, at: l.center(211, 153), size: l.size(158, 50), kind: .primary, title: "Confirm map")
    }

    func layoutHelp(_ l: ControlGeometry) {
        explanation.textAlignment = .left
        panel.isHidden = false
        if page != .flight {
            panel.bounds.size = l.size(634, 370)
            panel.center = l.center(0, 0)
            guide.isHidden = false
            guide.transform = CGAffineTransform(scaleX: l.k, y: l.k)
            guide.center = panel.center
            place(.closeHelp, at: l.center(0, 148), size: l.size(157, 50), kind: .primary)
            return
        }
        explanation.isHidden = false
        let w = 590 * l.k, h = 371 * l.k
        panel.frame = CGRect(x: l.rect.midX - w / 2, y: l.rect.midY - h / 2, width: w, height: h)
        explanation.font = TouchTheme.font(16 * l.k, weight: .medium)
        explanation.frame = panel.frame.insetBy(dx: 29 * l.k, dy: 15 * l.k)
        explanation.frame.size.height -= 60 * l.k
        explanation.text = """
        Tap Take off, then push Power forward to leave the hangar. Pull back to slow down. Move sideways to roll.

        Drag Steer or either attack button to turn and pitch. Flight Y reverses vertical steering. Hold Boost for thrust. Pull back to brake.

        Enemy shows the nearest airborne craft relative to your ship. In space, a directional icon points toward incoming fire. Land in a landing zone.
        """
        place(.closeHelp, at: l.center(0, 139), size: l.size(157, 50), kind: .primary)
    }
}

// Compare each player's own snapshots. Prefer damage when events coincide.
struct CombatFeedback {
    enum Event { case hit, grenade, shot, launch, boost }
    private var lastShot = -Double.infinity
    private var lastHit = -Double.infinity

    mutating func event(from old: BFStatus, to new: BFStatus, now: TimeInterval) -> Event? {
        guard old.screen == new.screen, GamePage(rawValue: new.screen)?.playing == true,
              new.tick > old.tick, old.health > 0 else { return nil }
        let flight = new.screen == GamePage.flight.rawValue
        let incoming = flight && new.flags & 0xF00000 != 0 && old.flags & 0xF00000 == 0
        if (new.health < old.health || incoming) && now - lastHit >= 0.12 {
            lastHit = now
            return .hit
        }
        if flight {
            if old.flags & 8192 != 0 && new.flags & 8192 == 0 { return .launch }
            if old.flags & 16384 == 0 && new.flags & 16384 != 0 { return .boost }
        }
        guard flight || new.screen == GamePage.soldier.rawValue else { return nil }
        if !flight && old.flags & new.flags & 2048 != 0, old.secondarySlot == new.secondarySlot,
           new.secondary >= 0, new.secondary < old.secondary {
            return .grenade
        }
        if old.weapon == new.weapon, new.shots > old.shots, now - lastShot >= 0.075 {
            lastShot = now
            return .shot
        }
        return nil
    }
}

// The same design coordinates as ControlGeometry. Scale once with the panel.
@MainActor
private func makeControlGuide() -> UIView {
    let view = UIView(frame: CGRect(x: 0, y: 0, width: 634, height: 370))
    view.isUserInteractionEnabled = false
    view.isAccessibilityElement = true
    view.accessibilityTraits = .staticText
    view.accessibilityIdentifier = "controls.guide"
    view.accessibilityLabel = """
    Hold forward for one second to sprint. Drag on the right to aim. While moving, tap Roll.
    More shows available items and orders. To play on TV, connect both devices to the same Wi-Fi.
    Swipe down from the top right to open Control Center. Tap Screen Mirroring, then select your TV.
    """
    let ice = TouchTheme.ice, white = TouchTheme.text, gold = TouchTheme.gold
    func outline(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat,
                 highlight: Bool = false) {
        let box = UIView(frame: CGRect(x: x, y: y, width: w, height: h))
        box.layer.cornerRadius = radius
        box.layer.borderWidth = highlight ? 3 : 1
        box.layer.borderColor = (highlight ? gold : ice.withAlphaComponent(0.5)).cgColor
        box.backgroundColor = ice.withAlphaComponent(0.035)
        view.addSubview(box)
    }
    func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
               _ size: CGFloat, _ color: UIColor) {
        let line = UILabel(frame: CGRect(x: x - width/2, y: y - 12, width: width, height: 24))
        line.text = text
        line.textAlignment = .center
        line.textColor = color
        line.font = TouchTheme.font(size, weight: color == white ? .bold : .semibold)
        line.adjustsFontSizeToFitWidth = true
        view.addSubview(line)
    }
    func icon(_ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tint: UIColor) {
        let image = UIImageView(image: UIImage(systemName: name, withConfiguration:
            UIImage.SymbolConfiguration(pointSize: size, weight: .semibold)))
        image.tintColor = tint
        image.sizeToFit()
        image.center = CGPoint(x: x, y: y)
        view.addSubview(image)
    }
    let actions = [("chevron.up.2", "Sprint", "Hold ↑ 1s"),
                   ("hand.draw", "Aim", "Drag right side"),
                   ("arrow.triangle.2.circlepath", "Roll", "Move + tap Roll"),
                   ("ellipsis", "More", "Items & orders")]
    for (index, action) in actions.enumerated() {
        let x = 92 + CGFloat(index) * 150
        outline(x - 28, 10, 56, 56, 28)
        icon(action.0, x, 38, 25, white)
        label(action.1, x, 78, 146, 18, white)
        label(action.2, x, 100, 146, 14, ice)
    }
    outline(22, 114, 590, 1, 0)
    label("Play on TV", 253, 132, 129, 19, white)
    icon("wifi", 342, 132, 15, ice)
    label("Same Wi-Fi", 405, 132, 100, 14, ice)

    // Landscape phone and the swipe origin.
    outline(26, 162, 176, 94, 20)
    outline(34, 197, 6, 24, 3)
    icon("wifi", 153, 174, 10, white)
    icon("battery.100", 177, 174, 11, white)
    icon("circle.fill", 176, 188, 10, ice)
    icon("arrow.down", 176, 215, 43, ice)

    // Enlarge the mirroring glyph in a simplified Control Center.
    outline(236, 157, 162, 104, 20)
    let tiles = ["wifi", "airplane", "lock.rotation", "rectangle.on.rectangle"]
    for (i, symbol) in tiles.enumerated() {
        let x = 247 + CGFloat(i % 2) * 47, y = 167 + CGFloat(i / 2) * 44
        outline(x, y, 42, 40, 12, highlight: i == 3)
        icon(symbol, x + 21, y + 20, 19, white)
    }
    outline(343, 167, 43, 84, 12)
    icon("sun.max.fill", 364, 230, 18, white)

    outline(433, 157, 174, 104, 20)
    icon("rectangle.on.rectangle", 520, 176, 15, white)
    label("Screen Mirroring", 520, 196, 160, 14, white)
    outline(445, 209, 150, 1, 0)
    icon("tv", 453, 234, 14, white)
    label("Living Room TV", 520, 234, 109, 13, white)
    icon("checkmark", 587, 234, 14, ice)
    for (i, title) in ["Open Control Center", "Tap Screen Mirroring", "Select your TV"].enumerated() {
        let x = 114 + CGFloat(i) * 203
        icon("\(i + 1).circle.fill", x - 84, 278, 17, ice)
        label(title, x + 12, 278, 165, 15, white)
    }
    label("Swipe down from top right", 114, 298, 200, 13, ice)
    return view
}
