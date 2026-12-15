import Foundation
import Network
import QuartzCore

// The service version pins the little-endian iPhone BFInput / BFStatus layout.
// A single TCP stream per phone orders button edges, seat changes and images.
@MainActor
final class NearbyLink {
    static let service = "_bf2room2._tcp"
    static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 3
        let params = NWParameters(tls: nil, tcp: tcp)
        params.includePeerToPeer = true
        params.prohibitedInterfaceTypes = [.cellular]
        return params
    }

    enum Kind: UInt8 { case hello, seat, pad, status, image, displayed }
    let connection: NWConnection
    var seat = 0
    var awaitingImage = false
    var received: ((Kind, Data) -> Void)?
    var ended: (() -> Void)?
    private var pending = BFInput()
    private var lastInput = 0.0
    private var lastPad = BFInput()
    private var lastStatus = BFStatus()
    private var lastTV: Bool?
    private var sentAt = 0.0
    private let limit: Int

    init(_ connection: NWConnection, host: Bool) {
        self.connection = connection
        limit = host ? 69 : 1_048_576
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready: self?.read(4, header: true)
                case .failed, .cancelled: self?.close()
                default: break
                }
            }
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            if self?.seat == 0 { self?.close() }
        }
    }

    func close() {
        connection.stateUpdateHandler = nil
        connection.cancel()
        let callback = ended
        ended = nil
        received = nil
        callback?()
    }

    func send(_ kind: Kind, _ payload: Data = Data()) {
        var packet = withUnsafeBytes(of: UInt32(payload.count + 1).bigEndian) { Data($0) }
        packet.append(kind.rawValue)
        packet.append(payload)
        connection.send(content: packet, completion: .contentProcessed { [weak self] error in
            MainActor.assumeIsolated {
                if error != nil { self?.close() }
            }
        })
    }

    private func read(_ size: Int, header: Bool) {
        connection.receive(minimumIncompleteLength: size, maximumLength: size) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let data, data.count == size, error == nil else { self.close(); return }
                if header {
                    let length = Int(data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian })
                    guard (1...self.limit).contains(length) else { self.close(); return }
                    self.read(length, header: false)
                } else {
                    guard let kind = Kind(rawValue: data[data.startIndex]) else { self.close(); return }
                    self.received?(kind, Data(data.dropFirst()))
                    if done { self.close() } else if self.received != nil { self.read(4, header: true) }
                }
            }
        }
    }

    // Each endpoint sends either inputs or status. Refresh unchanged holds
    // well inside the 400 ms stale-input timeout, but never merge tap edges.
    func sendPad(_ pad: BFInput) {
        let now = CACurrentMediaTime()
        if pad.tapped == 0 && pad.tappedMenu == 0 && pad.flags == 0 &&
            pad.yaw == 0 && pad.pitch == 0 && pad.held == lastPad.held &&
            pad.heldMenu == lastPad.heldMenu && pad.moveX == lastPad.moveX &&
            pad.moveY == lastPad.moveY && pad.aimX == lastPad.aimX &&
            pad.aimY == lastPad.aimY && now - sentAt < 0.15 { return }
        lastPad = pad
        sentAt = now
        send(.pad, withUnsafeBytes(of: pad) { Data($0) })
    }

    func sendStatus(_ state: BFStatus, external: Bool) {
        let now = CACurrentMediaTime()
        // The controller displays health and inventory. Camera pose and tick
        // changes alone need no redraw or network packet.
        if lastTV == external && state.sameControls(as: lastStatus) && state.screen == lastStatus.screen &&
            state.flags == lastStatus.flags && state.clip == lastStatus.clip &&
            state.reserve == lastStatus.reserve && state.secondary == lastStatus.secondary &&
            state.shots == lastStatus.shots && state.health == lastStatus.health && now - sentAt < 0.5 { return }
        lastTV = external
        lastStatus = state
        sentAt = now
        var packet = Data([external ? 1 : 0])
        withUnsafeBytes(of: state) { packet.append(contentsOf: $0) }
        send(.status, packet)
    }

    func acceptPad(_ data: Data) {
        guard data.count == MemoryLayout<BFInput>.size else { close(); return }
        var next = data.withUnsafeBytes { $0.loadUnaligned(as: BFInput.self) }
        guard [next.moveX, next.moveY, next.aimX, next.aimY, next.yaw, next.pitch]
            .allSatisfy({ $0.isFinite && abs($0) <= 8 }) else { return }
        if next.flags & 2 == 0 {
            next.tapped |= pending.tapped
            next.tappedMenu |= pending.tappedMenu
            next.yaw += pending.yaw
            next.pitch += pending.pitch
        }
        pending = next
        lastInput = CACurrentMediaTime()
    }

    func sample() -> BFInput {
        if CACurrentMediaTime() - lastInput > 0.4 { pending = BFInput() }
        defer {
            pending.tapped = 0
            pending.tappedMenu = 0
            pending.yaw = 0
            pending.pitch = 0
            pending.flags = 0
        }
        return pending
    }
}
