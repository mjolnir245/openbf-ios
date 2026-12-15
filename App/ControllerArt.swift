import UIKit

/// The decorative stick follows the touch independently of the engine frame rate.
final class StickView: UIView {
    let knob = UIView()
    private let caption = UILabel()
    private let marks = CAShapeLayer()
    private var moving = false
    private var name: String = ""
    private var home = CGPoint.zero
    var radius: CGFloat { bounds.width * 0.34 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = [.allowsDirectInteraction]
        layer.borderWidth = 1
        layer.addSublayer(marks)
        marks.fillColor = UIColor.clear.cgColor
        marks.lineWidth = 1.2
        knob.layer.borderWidth = 1.5
        addSubview(knob)
        caption.textAlignment = .center
        caption.textColor = TouchTheme.text
        caption.adjustsFontSizeToFitWidth = true
        caption.minimumScaleFactor = 0.7
        knob.addSubview(caption)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ name: String, center: CGPoint, diameter: CGFloat, external: Bool) {
        self.name = name
        self.home = center
        self.center = center
        let movement = name == "MOVE" || name == "POWER"
        accessibilityIdentifier = "stick." + (movement ? "move" : "aim")
        accessibilityLabel = movement ? "Move" : "Aim"
        accessibilityHint = name == "SWIPE" ? "Swipe to turn the camera" : "Drag away from center to steer"
        bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        layer.cornerRadius = diameter / 2
        let r = diameter / 2
        let path = UIBezierPath()
        for i in 0..<40 {
            let a = CGFloat(i) * .pi / 20
            let len: CGFloat = i % 10 == 0 ? 11 : i % 5 == 0 ? 6 : 3
            path.move(to: CGPoint(x: r + (r - 4) * cos(a), y: r + (r - 4) * sin(a)))
            path.addLine(to: CGPoint(x: r + (r - 4 - len) * cos(a), y: r + (r - 4 - len) * sin(a)))
        }
        marks.path = path.cgPath
        marks.strokeColor = TouchTheme.ice.withAlphaComponent(external ? 0.6 : 0.43).cgColor
        layer.borderColor = TouchTheme.ice.withAlphaComponent(external ? 0.65 : 0.48).cgColor
        backgroundColor = TouchTheme.dark.withAlphaComponent(external ? 0.93 : 0.23)
        knob.bounds = CGRect(x: 0, y: 0, width: diameter * 0.43, height: diameter * 0.43)
        knob.layer.cornerRadius = knob.bounds.width / 2
        knob.backgroundColor = external ? UIColor(red: 0.10, green: 0.27, blue: 0.37, alpha: 1)
            : TouchTheme.dark.withAlphaComponent(0.58)
        knob.layer.borderColor = TouchTheme.ice.withAlphaComponent(0.87).cgColor
        caption.frame = knob.bounds.insetBy(dx: 4, dy: 0)
        caption.font = TouchTheme.font(min(diameter * 0.085, 13), weight: .bold, mono: true)
        caption.text = name
        isHidden = false
        reset()
    }

    func show(origin: CGPoint, direction: CGPoint) {
        center = origin
        moving = true
        knob.center = CGPoint(x: bounds.midX + direction.x * radius, y: bounds.midY + direction.y * radius)
        knob.layer.borderColor = TouchTheme.ice.cgColor
        caption.isHidden = true
        alpha = 1
    }

    func reset() {
        moving = false
        center = home
        knob.center = CGPoint(x: bounds.midX, y: bounds.midY)
        caption.isHidden = false
        alpha = name == "SWIPE" ? 0.58 : 1
    }
}

/// Drawn only on the phone while an external screen owns the game.
final class DeckView: UIView {
    private let gradient = CAGradientLayer()
    private let rule = CAShapeLayer()
    let title = UILabel()
    private let output = UILabel()
    private let meter = UILabel()
    private let bar = UIView()
    private let fill = UIView()
    private let tv = UIImageView(image: UIImage(systemName: "airplayvideo"))
    private var hp: CGFloat = 0
    private var playing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = true
        gradient.type = .radial
        gradient.colors = [UIColor(red: 0.07, green: 0.17, blue: 0.25, alpha: 1).cgColor,
                           UIColor(red: 0.016, green: 0.046, blue: 0.092, alpha: 1).cgColor,
                           UIColor(red: 0.005, green: 0.018, blue: 0.039, alpha: 1).cgColor]
        gradient.locations = [0, 0.72, 1]
        gradient.startPoint = CGPoint(x: 0.5, y: 0.38)
        gradient.endPoint = CGPoint(x: 1.1, y: 1.22)
        layer.addSublayer(gradient)
        layer.addSublayer(rule)
        rule.strokeColor = TouchTheme.ice.withAlphaComponent(0.17).cgColor
        rule.fillColor = nil
        rule.lineWidth = 1
        for label in [title, output, meter] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.67
            addSubview(label)
        }
        output.text = "TV CONNECTED"
        output.font = TouchTheme.font(11, weight: .bold, mono: true)
        output.textColor = TouchTheme.ice
        output.accessibilityIdentifier = "tv.connected"
        title.font = TouchTheme.font(24, weight: .bold)
        title.textColor = TouchTheme.text
        meter.font = TouchTheme.font(14, weight: .semibold, mono: true)
        meter.textColor = TouchTheme.text
        bar.backgroundColor = TouchTheme.ice.withAlphaComponent(0.12)
        bar.layer.cornerRadius = 2
        bar.addSubview(fill)
        fill.layer.cornerRadius = 2
        addSubview(bar)
        tv.tintColor = TouchTheme.ice
        tv.contentMode = .scaleAspectFit
        addSubview(tv)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
        let cx = playing ? bounds.width * 0.29 : bounds.midX, h = bounds.height
        let width = min(240, bounds.width * 0.32)
        let y = max(9, h * 0.035)
        tv.frame = CGRect(x: cx - 55, y: y, width: 18, height: 16)
        output.frame = CGRect(x: cx - 34, y: y, width: 92, height: 16)
        title.frame = CGRect(x: cx - width / 2, y: y + 19, width: width, height: 30)
        bar.frame = CGRect(x: cx - width * 0.42, y: y + 56, width: width * 0.84, height: 4)
        meter.frame = CGRect(x: cx - width / 2, y: y + 66, width: width, height: 22)
        updateFill()
        let path = UIBezierPath()
        for direction: CGFloat in [-1, 1] {
            let base = cx + direction * width * 0.55
            path.move(to: CGPoint(x: base, y: y + 14))
            path.addLine(to: CGPoint(x: base + direction * 24, y: y + 38))
            path.addLine(to: CGPoint(x: base + direction * 65, y: y + 38))
            path.move(to: CGPoint(x: base, y: h - 23))
            path.addLine(to: CGPoint(x: base + direction * 20, y: h - 43))
            path.addLine(to: CGPoint(x: bounds.midX + direction * (bounds.midX - 44), y: h - 43))
        }
        rule.path = path.cgPath
    }

    private func updateFill() {
        fill.backgroundColor = hp < 0.25 ? .systemOrange : TouchTheme.ice
        fill.frame = CGRect(x: 0, y: 0, width: bar.bounds.width * hp, height: bar.bounds.height)
    }

    func update(_ state: BFStatus, page: GamePage) {
        if playing != page.playing {
            playing = page.playing
            setNeedsLayout()
        }
        title.text = page.title
        let soldier = page == .soldier
        bar.isHidden = !soldier
        meter.isHidden = !soldier
        if soldier {
            let ammo = state.clip < 0 ? "∞" : "\(state.clip) / \(state.reserve)"
            let alt = state.flags & 1024 == 0 ? "–" : state.secondary < 0 ? "∞" : String(state.secondary)
            let primary = state.action(.fire)?.title.uppercased() ?? "AMMO"
            let secondary = state.action(.secondary)?.title.uppercased() ?? "ALT"
            let first = state.clip < 0 ? primary : "\(primary) \(ammo)"
            let second = state.secondary < 0 ? secondary : "\(secondary) \(alt)"
            let items = [state.primaryAction == 0 ? nil : first, state.secondaryAction == 0 ? nil : second]
            meter.text = state.flags & 16 == 0 ? items.compactMap { $0 }.joined(separator: "   ") : "RELOADING"
            hp = CGFloat(state.health)
            updateFill()
        }
    }
}

// One readout per pilot, also placed over each external display viewport.
final class FlightReadout: UIView {
    private let status = UILabel()
    private let warning = UILabel()
    private let hitIndicator = UIImageView()
    private static let hitSymbols = ["", "arrow.up", "arrow.down", "arrow.left", "arrow.right",
                                     "chevron.up", "chevron.down"].map { $0.isEmpty ? nil : UIImage(systemName: $0) }
    private static let bearings = ["", "AHEAD", "BEHIND", "LEFT", "RIGHT", "ABOVE", "BELOW"]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        isUserInteractionEnabled = false
        for label in [status, warning] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.65
            label.layer.cornerRadius = 7
            label.clipsToBounds = true
            addSubview(label)
        }
        status.textColor = TouchTheme.text
        status.backgroundColor = TouchTheme.dark.withAlphaComponent(0.87)
        warning.textColor = .white
        warning.backgroundColor = UIColor(red: 0.67, green: 0.10, blue: 0.06, alpha: 0.94)
        hitIndicator.tintColor = TouchTheme.text
        hitIndicator.alpha = 0.30
        hitIndicator.contentMode = .scaleAspectFit
        hitIndicator.isHidden = true
        hitIndicator.isAccessibilityElement = true
        hitIndicator.accessibilityIdentifier = "flight.hitIndicator"
        addSubview(hitIndicator)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height * 0.46
        status.frame = CGRect(x: 0, y: 0, width: bounds.width, height: h)
        warning.frame = CGRect(x: 0, y: bounds.height - h, width: bounds.width, height: h)
        let iconSize = h * 0.85
        hitIndicator.frame = CGRect(x: (bounds.width - iconSize) * 0.5,
                                    y: warning.frame.midY - iconSize * 0.5,
                                    width: iconSize, height: iconSize)
        for label in [status, warning] { label.font = TouchTheme.font(h * 0.51, weight: .bold, mono: true) }
    }

    static func bearing(_ code: UInt32) -> String {
        bearings.indices.contains(Int(code)) ? bearings[Int(code)] : ""
    }

    func update(_ s: BFStatus) {
        isHidden = s.screen != GamePage.flight.rawValue
        guard !isHidden else { return }
        let contact = Self.bearing(s.flags >> 16 & 15)
        let incomingCode = s.flags >> 20 & 15
        let incoming = Self.bearing(incomingCode)
        let inSpace = s.flags & 4096 != 0
        let hull = "HULL \(Int((s.health * 100).rounded()))%"
        let target = contact.isEmpty ? "" : "   ENEMY \(contact)  \(s.clip)m"
        status.text = "  " + hull + target + "  "
        warning.isHidden = inSpace || incoming.isEmpty
        warning.text = warning.isHidden ? nil : "HIT FROM " + incoming
        hitIndicator.isHidden = !inSpace || incoming.isEmpty
        if !hitIndicator.isHidden {
            hitIndicator.image = Self.hitSymbols[Int(incomingCode)]
            hitIndicator.accessibilityLabel = "Hit from " + incoming.lowercased()
        }
    }
}
