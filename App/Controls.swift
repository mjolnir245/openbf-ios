import UIKit

// Values shared with bf_menu_sound in mobile.rs.
enum MenuCue: UInt32 {
    case select = 1, accept, exit, cancel
}

// Screen numbers are returned by App::mobile_screen in windowed/mobile.rs.
enum GamePage: UInt32 {
    case title, menu, loading, side, post, unit, soldier, vehicle, flight
    case pause, results, waiting, message, profile, missions, map, movie

    var playing: Bool { self == .soldier || self == .vehicle || self == .flight }
    var deploying: Bool { self == .side || self == .post || self == .unit }
    var title: String {
        switch self {
        case .title: return "Battlefront II"
        case .menu: return "Game menu"
        case .loading: return "Loading"
        case .side: return "Choose side"
        case .post: return "Choose post"
        case .unit: return "Choose class"
        case .soldier: return "Infantry"
        case .vehicle: return "Vehicle"
        case .flight: return "Flight"
        case .pause: return "Paused"
        case .results: return "Results"
        case .waiting: return "Spectating"
        case .message: return "Objective"
        case .profile: return "Profile"
        case .missions: return "Instant Action"
        case .map: return "Objectives"
        case .movie: return "Cinematic"
        }
    }
}

enum Command: String, CaseIterable {
    case fire, secondary, zoom, jump, stance, sprint, reload, use, swap, swapAlt, view, score
    case follow, hold, ease, advance, acceptHero, declineHero, stunt, reverse, previousSeat
    case up, down, left, right, confirm, back, pause, prevPage, nextPage, square
    case objective, details, hints, shop, symbols, nextClass, previousClass
    case toggleUI, invertFlight, batterySaver, options, aimMode, aimSpeed, returnPad, quick, hoth, endor, space, heroes, help, closeHelp

    // The engine's fixed-tick PadState flags (core/src/sim/input.rs).
    func pad(_ page: GamePage) -> UInt32 {
        switch self {
        case .fire: return 1 << 0
        case .jump: return 1 << 1
        case .stance: return 1 << 2
        case .sprint: return 1 << 3
        case .zoom: return 1 << 4
        case .reload: return 1 << 5
        case .use: return 1 << 6
        case .swap: return 1 << 7
        case .secondary: return 1 << 8
        case .follow: return 1 << 9
        case .hold: return 1 << 10
        case .ease: return 1 << 11
        case .advance: return 1 << 12
        case .nextClass: return 1 << 13
        case .previousClass, .score: return 1 << 14
        case .swapAlt: return 1 << 15
        case .acceptHero: return 1 << 24
        case .declineHero: return 1 << 25
        case .view: return 1 << 27
        case .reverse: return 1 << 28
        case .stunt: return 1 << 29
        case .previousSeat: return (1 << 14) | (1 << 7)
        case .up where page.deploying: return 1 << 16
        case .down where page.deploying: return 1 << 17
        case .left where page.deploying: return 1 << 18
        case .right where page.deploying: return 1 << 19
        case .confirm where page.deploying: return 1 << 20
        case .back where page.deploying: return 1 << 21
        default: return 0
        }
    }

    func menu(_ page: GamePage) -> UInt32 {
        if page.deploying && self != .pause { return 0 }
        switch self {
        case .up: return 1
        case .down: return 2
        case .left: return 4 | 1024
        case .right: return 8 | 2048
        case .confirm: return page == .title ? 64 : 16
        case .back: return 32
        case .pause: return 64
        case .prevPage: return 128
        case .nextPage: return 256
        case .square: return 512
        case .symbols: return 8192
        case .objective: return 16384
        case .details: return 32768
        case .hints: return 65536
        case .shop: return 131072
        default: return 0
        }
    }

    func label(_ page: GamePage, flags: UInt32) -> (String, String) {
        switch self {
        case .fire: return ("Fire", "scope")
        case .secondary: return page == .soldier && flags & 2048 != 0
            ? ("Grenade", "burst.fill") : ("Alt fire", "burst.fill")
        case .zoom: return ("Zoom", "plus.magnifyingglass")
        case .jump:
            if page != .flight { return ("Jump", "arrow.up") }
            return flags & 8192 != 0 ? ("Take off", "airplane.departure") : ("Land", "airplane.arrival")
        case .toggleUI: return ("Show touch controls", "hand.tap")
        case .invertFlight: return ("Invert flight Y", "arrow.up.arrow.down")
        case .stance: return (flags & 32 == 0 ? "Crouch" : "Stand", "chevron.down.2")
        case .sprint: return (page == .soldier ? "Sprint" : "Boost", "forward.fill")
        case .reload: return ("Reload", "arrow.clockwise")
        case .use: return page == .soldier ? ("Use", "hand.tap.fill") : ("Exit", "rectangle.portrait.and.arrow.right")
        case .swap: return (page == .soldier ? "Swap" : "Seat", "arrow.left.arrow.right")
        case .previousSeat: return ("Prev seat", "arrow.turn.up.left")
        case .swapAlt: return ("Next alt", "arrow.triangle.2.circlepath")
        case .view: return ("View", "camera.viewfinder")
        case .score: return ("Score", "list.number")
        case .follow: return ("Follow", "person.2.fill")
        case .hold: return ("Hold", "hand.raised.fill")
        case .ease: return ("At ease", "figure.stand")
        case .advance: return ("Move out", "chevron.forward.2")
        case .acceptHero: return ("Play hero", "star.fill")
        case .declineHero: return ("Decline", "xmark")
        case .stunt: return ("Stunt", "arrow.triangle.2.circlepath")
        case .reverse: return ("Reverse", "arrow.uturn.left")
        case .up: return ("Up", "chevron.up")
        case .down: return ("Down", "chevron.down")
        case .left: return ("Left", "chevron.left")
        case .right: return ("Right", "chevron.right")
        case .confirm:
            switch page {
            case .title: return ("Start", "play.fill")
            case .unit: return ("Deploy", "arrow.up.circle.fill")
            case .loading, .movie: return ("Skip", "forward.end.fill")
            case .message: return ("Continue", "chevron.right")
            default: return ("Select", "checkmark")
            }
        case .back: return ("Back", "chevron.backward")
        case .pause: return page == .pause ? ("Resume", "play.fill") : ("Pause", "pause.fill")
        case .prevPage: return ("Page up", "chevron.up.2")
        case .nextPage: return ("Page down", "chevron.down.2")
        case .nextClass: return ("Next", "chevron.right")
        case .previousClass: return ("Prev", "chevron.left")
        case .square:
            if page == .profile { return ("Delete", "delete.left") }
            return (page == .results ? "Done" : "Square", "square")
        case .objective: return ("Map", "map")
        case .details: return ("Details", "info.circle")
        case .hints: return ("Hints", "lightbulb")
        case .shop: return ("Buy", "cart")
        case .symbols: return ("Symbols", "number")
        case .batterySaver: return ("Battery Saver", "battery.75percent")
        case .options: return ("More", "ellipsis")
        case .returnPad, .closeHelp: return ("Close", "xmark")
        case .aimMode: return ("Aim", "dot.scope")
        case .aimSpeed: return ("Speed", "speedometer")
        case .quick: return ("Mos Eisley", "bolt.fill")
        case .hoth: return ("Hoth", "snowflake")
        case .heroes: return ("Hero Assault", "star.fill")
        case .space: return ("Space Hoth", "airplane")
        case .endor: return ("Endor", "leaf.fill")
        case .help: return ("Controls", "questionmark.circle")
        }
    }
}

enum TouchTheme {
    static let ice = UIColor(red: 0.49, green: 0.89, blue: 1.0, alpha: 1)
    static let gold = UIColor(red: 1.0, green: 0.78, blue: 0.33, alpha: 1)
    static let dark = UIColor(red: 0.028, green: 0.069, blue: 0.119, alpha: 1)
    static let text = UIColor(red: 0.92, green: 0.97, blue: 1.0, alpha: 1)

    static func font(_ size: CGFloat, weight: UIFont.Weight = .semibold, mono: Bool = false) -> UIFont {
        if mono { return .monospacedSystemFont(ofSize: size, weight: weight) }
        return .systemFont(ofSize: size, weight: weight)
    }
}

final class PadButton: UIView {
    enum Kind { case round, direction, utility, trigger, primary, wide, icon }
    let command: Command
    private let symbol = UIImageView()
    private let caption = UILabel()
    private var kind: Kind = .round
    private var external = false
    var activated: (() -> Void)?
    var pressed = false { didSet { if oldValue != pressed { restyle() } } }
    var marked = false { didSet { if oldValue != marked { restyle() } } }

    init(_ command: Command) {
        self.command = command
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "pad.\(command.rawValue)"
        caption.textAlignment = .center
        caption.adjustsFontSizeToFitWidth = true
        caption.minimumScaleFactor = 0.7
        symbol.contentMode = .scaleAspectFit
        symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(weight: .semibold)
        addSubview(symbol)
        addSubview(caption)
        layer.borderWidth = 1.1
        layer.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityActivate() -> Bool { activated?(); return true }

    func configure(_ page: GamePage, flags: UInt32, kind: Kind, external: Bool, title: String? = nil, action: TouchAction? = nil) {
        self.kind = kind
        self.external = external
        let (label, icon) = command.label(page, flags: flags)
        let switching = command == .swapAlt || command == .swap
        accessibilityLabel = action.map { switching ? "Switch to " + $0.spoken : $0.spoken } ?? title ?? label
        accessibilityHint = action == .block ? "Hold to block" : nil
        caption.text = title ?? action?.title ?? label
        symbol.image = UIImage(systemName: switching ? icon : action?.symbol ?? icon) ?? UIImage(systemName: "circle")
        caption.isHidden = kind == .direction || kind == .icon
        layer.cornerRadius = kind == .wide || kind == .primary ? min(16, bounds.height * 0.34)
            : kind == .utility || kind == .direction ? 14 : min(bounds.width, bounds.height) / 2
        layer.cornerCurve = kind == .round || kind == .trigger || kind == .icon ? .circular : .continuous
        setNeedsLayout()
        restyle()
    }

    private func restyle() {
        let accent = kind == .trigger || kind == .primary ? TouchTheme.gold : TouchTheme.ice
        let lit = marked || pressed
        let filled = lit || kind == .primary
        let ink: UIColor = filled ? TouchTheme.dark : (kind == .trigger ? TouchTheme.gold : TouchTheme.text)
        symbol.tintColor = ink
        caption.textColor = ink
        layer.borderColor = (lit || kind == .trigger || kind == .primary
                             ? accent : TouchTheme.ice.withAlphaComponent(external ? 0.46 : 0.52)).cgColor
        layer.borderWidth = kind == .trigger ? 2.2 : 1.0
        if filled {
            backgroundColor = accent.withAlphaComponent(pressed ? 1 : 0.91)
        } else {
            backgroundColor = external ? UIColor(red: 0.07, green: 0.16, blue: 0.235, alpha: 0.98)
                : TouchTheme.dark.withAlphaComponent(kind == .direction || kind == .round ? 0.48 : 0.71)
        }
        layer.shadowRadius = pressed ? 9 : 3
        layer.shadowOpacity = pressed ? 0.55 : 0.24
        layer.shadowColor = (pressed ? accent : UIColor.black).cgColor
        layer.shadowOffset = CGSize(width: 0, height: pressed ? 0 : 2)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        switch kind {
        case .direction, .icon:
            symbol.frame = CGRect(x: (w - 18) / 2, y: (h - 18) / 2, width: 18, height: 18)
        case .wide, .primary:
            let pointSize: CGFloat = min(w >= 110 ? 16 : 13, h * 0.34)
            caption.font = TouchTheme.font(pointSize, weight: .bold)
            let textWidth = min(w - 35, caption.intrinsicContentSize.width.rounded(.up))
            let start = (w - textWidth - 24) / 2
            symbol.frame = CGRect(x: start, y: (h - 17) / 2, width: 17, height: 17)
            caption.frame = CGRect(x: start + 23, y: 0, width: textWidth + 1, height: h)
        default:
            let font = min(h * 0.218, external ? 13 : 11)
            let sz = min(h * 0.43, 33)
            caption.font = TouchTheme.font(font, weight: .bold)
            let both = sz + font + 4
            symbol.frame = CGRect(x: (w - sz) / 2, y: (h - both) / 2, width: sz, height: sz)
            caption.frame = CGRect(x: 3, y: symbol.frame.maxY + 1, width: w - 6, height: font + 3)
        }
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
    }
}

// Host-only renderer policy. Never alter the fixed simulation or touch rate.
enum RenderPower {
    static func level(saver: Bool, lowPower: Bool, thermal: ProcessInfo.ThermalState) -> UInt32 {
        switch thermal {
        case .serious, .critical: return 3
        default: return lowPower ? 2 : (saver ? 1 : 0)
        }
    }
}


// Wire IDs shared with windowed/touch_actions.rs. Zero means no action.
enum TouchAction: UInt8 {
    case none = 0
    case fire = 1
    case slash = 2
    case block = 3
    case saberThrow = 4
    case pull = 5
    case push = 6
    case lightning = 7
    case choke = 8
    case reload = 9
    case lock = 10
    case enter = 11
    case exit = 12
    case crouch = 13
    case stand = 14
    case roll = 15
    case deploy = 16
    case jump = 17
    case jet = 18
    case takeOff = 19
    case land = 20
    case zoom = 21
    case unzoom = 22
    case grenade = 23
    case rock = 24
    case repair = 25
    case mine = 26
    case detpack = 27
    case detonate = 28
    case supply = 29
    case turret = 30
    case droid = 31
    case damage = 32
    case armor = 33
    case heal = 34
    case protect = 35
    case poison = 36
    case cloak = 37
    case reveal = 38
    case flame = 39
    case rocket = 40
    case mortar = 41
    case torpedo = 42
    case cannon = 43
    case missile = 44
    case bomb = 45
    case beam = 46
    case laser = 47
    case tow = 48
    case shieldOn = 49
    case shieldOff = 50
    case returnControl = 51
    case destruct = 52
    case claw = 53
    case chop = 54
    case spear = 55
    case headGun = 56
    case chinGun = 57
    case rearGun = 58
    case guided = 59
    case chainGun = 60
    case triShot = 61
    case arc = 62
    case emp = 63
    case launch = 64
    case rifle = 65
    case pistol = 66
    case shotgun = 67
    case bowcaster = 68
    case sniper = 69
    case wingGun = 71
    case prone = 72
    case leap = 73
    case jetOff = 74
    case changeClass = 75

    var title: String {
        switch self {
        case .none: return "none"
        case .fire: return "Fire"
        case .slash: return "Slash"
        case .block: return "Block"
        case .saberThrow: return "Throw"
        case .pull: return "Pull"
        case .push: return "Push"
        case .lightning: return "Lightning"
        case .choke: return "Choke"
        case .reload: return "Reload"
        case .lock: return "Lock"
        case .enter: return "Enter"
        case .exit: return "Exit"
        case .crouch: return "Crouch"
        case .stand: return "Stand"
        case .roll: return "Roll"
        case .deploy: return "Deploy"
        case .jump: return "Jump"
        case .jet: return "Jet"
        case .takeOff: return "Take off"
        case .land: return "Land"
        case .zoom: return "Zoom"
        case .unzoom: return "Unzoom"
        case .grenade: return "Grenade"
        case .rock: return "Rock"
        case .repair: return "Repair"
        case .mine: return "Mine"
        case .detpack: return "Detpack"
        case .detonate: return "Detonate"
        case .supply: return "Supply"
        case .turret: return "Turret"
        case .droid: return "Droid"
        case .damage: return "Damage+"
        case .armor: return "Armor+"
        case .heal: return "Heal"
        case .protect: return "Protect"
        case .poison: return "Poison"
        case .cloak: return "Cloak"
        case .reveal: return "Reveal"
        case .flame: return "Flame"
        case .rocket: return "Rocket"
        case .mortar: return "Mortar"
        case .torpedo: return "Torpedo"
        case .cannon: return "Cannon"
        case .missile: return "Missile"
        case .bomb: return "Bomb"
        case .beam: return "Beam"
        case .laser: return "Laser"
        case .tow: return "Tow"
        case .shieldOn: return "Shield on"
        case .shieldOff: return "Shield off"
        case .returnControl: return "Return"
        case .destruct: return "Self-destruct"
        case .claw: return "Claw"
        case .chop: return "Chop"
        case .spear: return "Spear"
        case .headGun: return "Head gun"
        case .chinGun: return "Chin gun"
        case .rearGun: return "Rear gun"
        case .guided: return "Guided"
        case .chainGun: return "Rapid fire"
        case .triShot: return "Tri-shot"
        case .arc: return "Arc"
        case .emp: return "EMP"
        case .launch: return "Launch"
        case .rifle: return "Rifle"
        case .pistol: return "Pistol"
        case .shotgun: return "Shotgun"
        case .bowcaster: return "Bowcaster"
        case .sniper: return "Sniper"
        case .wingGun: return "Wing gun"
        case .prone: return "Prone"
        case .leap: return "Leap"
        case .jetOff: return "Jet off"
        case .changeClass: return "Class"
        }
    }

    var symbol: String {
        switch self {
        case .block, .shieldOn, .shieldOff, .armor, .protect: return "shield.fill"
        case .slash, .claw, .chop, .spear: return "figure.fencing"
        case .saberThrow: return "arrow.uturn.forward.circle"
        case .push: return "arrow.up.forward"
        case .pull: return "arrow.down.backward"
        case .lightning, .emp, .arc: return "bolt.fill"
        case .choke: return "hand.raised.fill"
        case .reload: return "arrow.clockwise"
        case .lock: return "viewfinder"
        case .changeClass: return "person.2.fill"
        case .enter: return "rectangle.portrait.and.arrow.right"
        case .exit, .returnControl: return "arrow.uturn.backward"
        case .crouch, .land, .prone, .jetOff: return "chevron.down.2"
        case .stand, .jump, .jet, .deploy, .leap: return "arrow.up"
        case .roll: return "arrow.triangle.2.circlepath"
        case .takeOff: return "airplane.departure"
        case .zoom: return "plus.magnifyingglass"
        case .unzoom: return "minus.magnifyingglass"
        case .repair: return "wrench.fill"
        case .supply, .heal: return "cross.case.fill"
        case .reveal, .cloak: return "eye.slash"
        case .flame: return "flame.fill"
        case .tow: return "link"
        case .grenade, .detpack, .detonate, .bomb, .destruct, .mine: return "burst.fill"
        default: return "scope"
        }
    }

    var spoken: String {
        switch self {
        case .changeClass: return "Change class"
        case .saberThrow: return "Throw lightsaber"
        case .push, .pull, .lightning, .choke: return "Force " + title
        case .damage: return "Increase team damage"
        case .armor: return "Increase team defense"
        case .detpack: return "Place detpack"
        case .guided: return "Guided rocket"
        default: return title
        }
    }
}

extension BFStatus {
    var selectedClass: String {
        withUnsafeBytes(of: deployName) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    var contextual: Bool { controls & 1 != 0 }
    var canMove: Bool { !contextual || controls & 2 != 0 }
    var canBoost: Bool { !contextual || controls & 16 != 0 }
    var powerShortcut: Bool { contextual && controls & 4 == 0 && nextAction != 0 }

    func sameControls(as other: BFStatus) -> Bool {
        (screen != GamePage.unit.rawValue || selectedClass == other.selectedClass) &&
        controls == other.controls && controlSeat == other.controlSeat &&
        primaryAction == other.primaryAction && secondaryAction == other.secondaryAction &&
        nextAction == other.nextAction && reloadAction == other.reloadAction &&
        useAction == other.useAction && stanceAction == other.stanceAction &&
        jumpAction == other.jumpAction && zoomAction == other.zoomAction &&
        (!contextual || (weapon == other.weapon && secondarySlot == other.secondarySlot))
    }

    func action(_ command: Command) -> TouchAction? {
        let id: UInt8
        switch command {
        case .fire: id = primaryAction
        case .secondary: id = secondaryAction
        case .reload: id = reloadAction
        case .use: id = useAction
        case .stance: id = stanceAction
        case .jump: id = jumpAction
        case .zoom: id = zoomAction
        case .swapAlt: id = nextAction
        case .swap: id = UInt8(truncatingIfNeeded: controls >> 8)
        default: return nil
        }
        return id == 0 ? nil : TouchAction(rawValue: id)
    }

    func offers(_ command: Command) -> Bool {
        guard contextual else { return true }
        switch command {
        case .fire, .secondary, .reload, .use, .stance, .jump, .zoom, .swapAlt:
            return action(command) != nil
        case .swap: return controls & 4 != 0
        case .previousSeat: return controls & 8 != 0
        case .sprint: return canBoost
        case .reverse, .stunt: return controls & 32 != 0
        case .follow: return controls & (64 | (1 << 17)) != 0
        case .hold: return controls & (64 | (1 << 19)) != 0
        case .ease: return controls & ((1 << 16) | (1 << 18)) != 0
        case .advance: return controls & ((1 << 16) | (1 << 19)) != 0
        case .view: return controls & 128 == 0
        default: return true
        }
    }
}
