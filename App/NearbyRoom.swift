import UIKit
import Network
import ImageIO

@MainActor
final class NearbyRoom {
    private weak var phone: PhoneController?
    private let button = UIButton(configuration: .filled())
    private let panel = UIView()
    private let rows = UIStackView()
    private let preview = UIImageView()
    private var browser: NWBrowser?
    private var listener: NWListener?
    private var hosts: [String: NWEndpoint] = [:]
    private var links: [NearbyLink] = []
    private var server: NearbyLink?
    private var name = ""
    private var launch: UInt32 = 0
    private var count = 1
    private var nextImage = 0.0
    private var encoderBusy = false
    private var decoding = false
    private var paused = false
    private var started = false
    private var disconnected = Set<Int>()
    private var results = false
    private var tv = false

    var guest: Bool { server != nil }
    var hosting: Bool { count > 1 }
    var open: Bool { !panel.isHidden }
    var shortSurface: Bool { count == 2 && !tv }
    var outputChanged: (() -> Void)?

    #if targetEnvironment(simulator)
    private var testName: String? {
        guard CommandLine.arguments.contains("-TestProfile"),
              let id = UserDefaults.standard.string(forKey: "RoomTestID"), UUID(uuidString: id) != nil
        else { return nil }
        return "BF Test " + id
    }
    #endif

    func install(_ phone: PhoneController) {
        self.phone = phone
        let view = phone.view!
        preview.frame = view.bounds
        preview.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        preview.backgroundColor = .black
        preview.isHidden = true
        view.insertSubview(preview, belowSubview: phone.controls)
        button.configuration?.title = "Nearby"
        button.configuration?.image = UIImage(systemName: "person.2.fill")
        button.configuration?.imagePadding = 7
        button.configuration?.baseBackgroundColor = TouchTheme.dark
        button.configuration?.baseForegroundColor = TouchTheme.ice
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addAction(UIAction { [weak self] _ in self?.phone?.controls.playCue(.accept); self?.browse() }, for: .touchUpInside)
        button.isHidden = true
        view.addSubview(button)
        panel.frame = view.bounds
        panel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        panel.isHidden = true
        panel.backgroundColor = TouchTheme.dark.withAlphaComponent(0.98)
        view.addSubview(panel)
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(scroll)
        rows.axis = .vertical
        rows.spacing = 10
        rows.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(rows)
        let area = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            button.topAnchor.constraint(equalTo: area.topAnchor, constant: 10),
            button.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -12),
            button.heightAnchor.constraint(equalToConstant: 44),
            scroll.topAnchor.constraint(equalTo: panel.safeAreaLayoutGuide.topAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: panel.safeAreaLayoutGuide.bottomAnchor),
            scroll.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            scroll.widthAnchor.constraint(equalTo: panel.safeAreaLayoutGuide.widthAnchor, multiplier: 0.8),
            rows.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            rows.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            rows.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            rows.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -12)
        ])
    }

    private func page(_ title: String, _ detail: String) {
        panel.isHidden = false
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (line, size) in [(title, 22.0), (detail, 15.0)] {
            let label = UILabel()
            label.text = line
            label.textAlignment = .center
            label.numberOfLines = 0
            label.font = .systemFont(ofSize: size, weight: .semibold)
            label.textColor = size > 20 ? TouchTheme.ice : .white
            rows.addArrangedSubview(label)
        }
    }

    private func action(_ title: String, cue: MenuCue = .accept, _ handler: @escaping (NearbyRoom) -> Void) {
        let b = UIButton(configuration: .tinted())
        b.tintColor = TouchTheme.ice
        b.configuration?.title = title
        b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        b.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            phone?.controls.playCue(cue)
            handler(self)
        }, for: .touchUpInside)
        rows.addArrangedSubview(b)
    }

    func leave(_ notice: String? = nil) {
        browser?.cancel()
        browser = nil
        listener?.cancel()
        listener = nil
        for link in links + [server].compactMap({ $0 }) {
            link.ended = nil
            link.close()
        }
        links.removeAll()
        hosts.removeAll()
        server = nil
        started = false
        disconnected.removeAll()
        results = false
        paused = false
        decoding = false
        phone?.controls.isGuest = false
        launch = 0
        count = 1

        panel.isHidden = true
        preview.isHidden = true
        preview.image = nil
        phone?.controls.cancelAll()
        phone?.controls.setExternal(tv)
        outputChanged?()
        if let notice {
            page("Nearby", notice)
            action("Done", cue: .exit) { $0.leave() }
        }
    }

    private func browse() {
        phone?.controls.cancelAll()
        let b = NWBrowser(for: .bonjour(type: NearbyLink.service, domain: nil), using: NearbyLink.parameters())
        browser = b
        b.browseResultsChangedHandler = { [weak self, weak b] results, _ in
            MainActor.assumeIsolated {
                guard let self, let b, self.browser === b else { return }
                self.hosts.removeAll()
                for item in results {
                    if case let .service(name, _, _, _) = item.endpoint { self.hosts[name] = item.endpoint }
                }
                #if targetEnvironment(simulator)
                if let key = self.testName, let endpoint = self.hosts[key] {
                    self.join(endpoint, key)
                    return
                }
                #endif
                self.list()
            }
        }
        b.stateUpdateHandler = { [weak self, weak b] state in
            MainActor.assumeIsolated {
                guard let self, let b, self.browser === b else { return }
                switch state {
                case .failed, .waiting: self.list("Check Wi-Fi and allow Local Network access in Settings.")
                default: break
                }
            }
        }
        list()
        b.start(queue: .main)
    }

    private func list(_ message: String? = nil) {
        page("Nearby multiplayer", message ?? (hosts.isEmpty ? "Looking for games over Wi-Fi…" : "Choose a host to join."))
        action("Host a game") { $0.host() }
        action("Back", cue: .exit) { $0.leave() }
        for key in hosts.keys.sorted() {
            if let endpoint = hosts[key] {
                action("Join " + key) { $0.join(endpoint, key) }
            }
        }
    }

    private func host() {
        browser?.cancel()
        browser = nil
        name = "Battlefront " + String(Int.random(in: 1000...9999))
        do {
            let params = NearbyLink.parameters()
            #if targetEnvironment(simulator)
            if let testName { name = testName }
            if testName == nil && CommandLine.arguments.contains("-RoomTestHost") {
                params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 38479)
            }
            #endif
            let l = try NWListener(using: params)
            listener = l
            if params.requiredLocalEndpoint == nil {
                l.service = .init(name: name, type: NearbyLink.service)
            }
            l.newConnectionHandler = { [weak self, weak l] connection in
                MainActor.assumeIsolated {
                    guard let self, let l, self.listener === l, self.links.count < 3 else { connection.cancel(); return }
                    self.accept(connection)
                }
            }
            l.stateUpdateHandler = { [weak self, weak l] state in
                MainActor.assumeIsolated {
                    guard let self, let l, self.listener === l else { return }
                    switch state {
                    case .failed, .waiting: self.leave("Check Wi-Fi and allow Local Network access in Settings.")
                    default: break
                    }
                }
            }
            l.start(queue: .main)
            lobby()
        } catch { leave(error.localizedDescription) }
    }

    private func accept(_ connection: NWConnection) {
        let link = NearbyLink(connection, host: true)
        links.append(link)
        link.received = { [weak self, weak link] kind, data in
            guard let self, let link else { return }
            switch kind {
            case .hello where link.seat == 0 && !hosting:
                link.seat = 1
                lobby()
            case .pad where hosting: link.acceptPad(data)
            case .displayed: link.awaitingImage = false
            default: link.close()
            }
        }
        link.ended = { [weak self, weak link] in
            guard let self else { return }
            links.removeAll { $0 === link }
            if !hosting {
                lobby()
            } else if let link {
                disconnected.insert(link.seat)
            }
        }
        link.start()
    }

    private func lobby() {
        let ready = links.filter { $0.seat > 0 }
        for (index, link) in ready.enumerated() {
            link.seat = index + 1
            link.send(.seat, Data([UInt8(link.seat), UInt8(ready.count + 1)]))
        }
        page(name + "   •   \(ready.count + 1)/4",
             ready.isEmpty ? "Ask friends to tap Nearby and join this room." :
             "Choose the same side for co-op. Connect AirPlay on this phone for split screen.")
        if !ready.isEmpty {
            for match in TouchControllerView.matches {
                action(match.name, cue: .select) { room in
                    room.page("Confirm map", match.name)
                    room.action("Cancel", cue: .cancel) { $0.lobby() }
                    room.action("Start match") { $0.begin(match.id) }
                }
            }
        }
        action("Close room", cue: .exit) { $0.leave() }
        #if targetEnvironment(simulator)
        if CommandLine.arguments.contains("-RoomTestHost"), ready.count == (testName == nil ? 3 : 1) {
            begin(1)
        }
        #endif
    }

    private func begin(_ map: UInt32) {
        guard links.contains(where: { $0.seat > 0 }) else { return }
        listener?.cancel()
        listener = nil
        count = 1 + links.filter { $0.seat > 0 }.count
        for link in links where link.seat == 0 { link.close() }
        launch = map
        panel.isHidden = true
        button.isHidden = true
        phone?.controls.cancelAll()
        outputChanged?()
    }

    private func join(_ endpoint: NWEndpoint, _ host: String) {
        browser?.cancel()
        browser = nil
        name = host
        page(host, "Connecting…")
        action("Cancel", cue: .cancel) { $0.leave() }
        let link = NearbyLink(NWConnection(to: endpoint, using: NearbyLink.parameters()), host: false)
        server = link
        phone?.controls.isGuest = true
        link.received = { [weak self] kind, data in self?.receive(kind, data) }
        link.ended = { [weak self] in self?.leave("The host closed the room or the connection was lost.") }
        link.start()
        link.send(.hello)
    }

    private func receive(_ kind: NearbyLink.Kind, _ data: Data) {
        guard let server else { return }
        switch kind {
        case .seat where data.count == 2 && (1...3).contains(data[0]):
            server.seat = Int(data[0])
            page(name + "   •   \(data[1])/4", "You’re Player \(server.seat + 1). Waiting for the host to start…")
            action("Leave room", cue: .exit) { $0.leave() }
        case .status where data.count == 1 + MemoryLayout<BFStatus>.size && server.seat > 0:
            let external = data[0] != 0
            let state = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 1, as: BFStatus.self) }
            guard state.health.isFinite, (0...1).contains(state.health), state.screen <= 16 else { server.close(); return }
            if !started {
                started = true
                button.isHidden = true
                panel.isHidden = true
            }
            preview.isHidden = external
            phone?.controls.setExternal(external)
            phone?.controls.update(state)
        case .image:
            guard !decoding else { server.close(); return }
            guard !preview.isHidden else { server.send(.displayed); return }
            decoding = true
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let image = CGImageSourceCreateWithData(data as CFData, nil).flatMap {
                    CGImageSourceCreateThumbnailAtIndex($0, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceShouldCacheImmediately: true,
                        kCGImageSourceThumbnailMaxPixelSize: 1600
                    ] as CFDictionary)
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.server === server else { return }
                    self.decoding = false
                    if let image, !self.preview.isHidden { self.preview.image = UIImage(cgImage: image) }
                    server.send(.displayed)
                }
            }
        default: server.close()
        }
    }

    func sendPad(_ input: BFInput) {
        guard let server, started else { return }
        if input.tappedMenu & 64 != 0 && !open {
            phone?.controls.cancelAll()
            page(name, "Player \(server.seat + 1)   •   Only the host can pause the match.")
            action("Continue", cue: .exit) { $0.panel.isHidden = true }
            action("Leave game", cue: .exit) { $0.leave() }
        }
        server.sendPad(open ? BFInput() : input)
    }

    func setTV(_ external: Bool) { tv = external }

    func prepare(_ input: BFInput) -> MatchFrame {
        var frame = MatchFrame()
        frame.pads[0] = open ? BFInput() : input
        guard hosting else { return frame }
        frame.players = UInt32(count)
        frame.pads[0].quickMatch = launch
        launch = 0
        for link in links { frame.pads[link.seat] = link.sample() }
        // An empty seat must not keep the remaining players on the stats pages.
        if results {
            for seat in disconnected { frame.pads[seat].tappedMenu = 16 }
        }
        let now = CACurrentMediaTime()
        if started && !paused && !tv && !encoderBusy && now >= nextImage {
            for link in links where !link.awaitingImage {
                frame.captureMask |= 1 << link.seat
            }
            if frame.captureMask != 0 { nextImage = now + 0.045 }
        }
        return frame
    }

    func publish(_ result: MatchResult) {
        guard !guest else { return }
        let screen = result.states[0].screen
        #if targetEnvironment(simulator)
        if screen == 0 && !hosting && !open && button.isHidden {
            if CommandLine.arguments.contains("-RoomTestHost") { host() }
            if CommandLine.arguments.contains("-RoomTestGuest") {
                if testName != nil { browse() }
                else { join(.hostPort(host: "127.0.0.1", port: 38479), "Test room") }
            }
        }
        #endif
        button.isHidden = screen != 0 || hosting || phone?.controls.touchUIVisible == false
        guard hosting, launch == 0 else { return }
        if screen == 0 || screen == 1 || screen == 13 || screen == 14 {
            leave()
            return
        }
        if screen == 2 { return }
        results = screen == GamePage.results.rawValue
        paused = screen == GamePage.pause.rawValue
        started = true
        for link in links {
            let i = link.seat
            link.sendStatus(result.states[i], external: tv)
        }
        guard !tv, !paused else { return }
        let work = links.compactMap { link -> (NearbyLink, CGImage)? in
            guard !link.awaitingImage, let image = result.images[link.seat] else { return nil }
            return (link, image)
        }
        guard !work.isEmpty else { return }
        encoderBusy = true
        for (link, _) in work { link.awaitingImage = true }
        // One encode batch and at most one unacknowledged image per guest.
        DispatchQueue.global(qos: .userInitiated).async {
            for (link, image) in work {
                let bytes = UIImage(cgImage: image).jpegData(compressionQuality: 0.55)
                DispatchQueue.main.async {
                    if let bytes { link.send(.image, bytes) } else { link.awaitingImage = false }
                }
            }
            DispatchQueue.main.async { self.encoderBusy = false }
        }
    }
}
