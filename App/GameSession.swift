import UIKit
import GameController
import Metal
import AVFoundation

/// A single session survives external scene connections, app suspension and
/// transitions between window scenes. The TV never contains a control view.
@MainActor
final class GameSession: NSObject {
    static let shared = GameSession()

    private let room = NearbyRoom()
    private var crop = CGRect.zero
    private let surface = CAMetalLayer()
    private weak var phone: PhoneController?
    private weak var television: TelevisionController?
    private var worker: EngineWorker?
    private var link: CADisplayLink?
    private var size = (width: UInt32(0), height: UInt32(0))
    private var inFlight = false
    private var displayDue = false
    private var changePending = false
    private var active = false
    private var ready = false
    private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var thermal = ProcessInfo.processInfo.thermalState
    #if targetEnvironment(simulator)
    private var nextConfirm = 0.0
    #endif
    private var lastScreen: UInt32?
    private var lastExternal: Bool?
    private let launchCheck = LaunchCheck()
    var startupError: String?

    private override init() {
        super.init()
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            NotificationCenter.default.addObserver(self, selector: #selector(controllerChanged),
                                                   name: name, object: nil)
        }
        surface.isOpaque = true
        surface.backgroundColor = UIColor.black.cgColor
        surface.contentsGravity = .resize
        surface.magnificationFilter = .linear
        surface.minificationFilter = .linear
        for name in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshPower), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(audioInterruption),
                                               name: AVAudioSession.interruptionNotification, object: nil)
    }

    @objc private nonisolated func controllerChanged(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.refreshControllers() }
    }

    private func refreshControllers() {
        guard let phone else { return }
        #if targetEnvironment(simulator)
        if let probe = GamepadProbe.shared {
            phone.controls.useControllers(probe.disconnected ? [] : [probe.controller])
            return
        }
        #endif
        phone.controls.useControllers(GCController.controllers())
    }

    func connect(_ controller: PhoneController) {
        phone = controller
        if let startupError {
            controller.showError(startupError)
            return
        }
        refreshControllers()
        controller.controls.playCue = { [weak self] cue in self?.worker?.play(cue) }
        room.install(controller)
        room.outputChanged = { [weak self] in
            self?.crop = .zero
            self?.updateOutput()
        }
        if ready { controller.ready() }
        updateOutput()
    }

    func connect(_ controller: TelevisionController) {
        guard television !== controller else { return }
        television = controller
        updateOutput()
    }

    func disconnect(_ controller: TelevisionController?) {
        guard television === controller else { return }
        television = nil
        updateOutput()
    }

    func disconnect(_ controller: PhoneController?) {
        guard phone === controller else { return }
        suspend()
        room.leave()
        phone = nil
    }

    func updateOutput() {
        guard let phone, startupError == nil else { return }
        if inFlight {
            changePending = true
            return
        }
        changePending = false
        let destination: UIView = television?.view ?? phone.canvas
        let bounds = destination.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }

        let external = television != nil
        let switched = surface.superlayer !== destination.layer
        room.setTV(external)
        if !room.guest && (switched || lastExternal != external) {
            phone.controls.cancelAll()
            phone.controls.setExternal(external)
            lastExternal = external
        }
        // Keep full screen aspect on both outputs. Cap fill rate independently
        // of the OS display mode. The engine can scale its world pass further.
        let scale = min(1600 / bounds.width, 720 / bounds.height, destination.window?.screen.scale ?? 2)
        let width = max(2, Int((bounds.width * scale / 2).rounded()) * 2)
        let height = max(2, Int((bounds.height * scale / (room.shortSurface ? 4 : 2)).rounded()) * 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if switched {
            surface.removeFromSuperlayer()
            destination.layer.insertSublayer(surface, at: 0)
        }
        if room.hosting && !external && !crop.isEmpty {
            let sx = bounds.width / crop.width, sy = bounds.height / crop.height
            surface.frame = CGRect(x: -crop.minX * sx, y: -crop.minY * sy,
                                   width: CGFloat(width) * sx, height: CGFloat(height) * sy)
        } else {
            surface.frame = bounds
        }
        surface.contentsScale = scale
        if size.width != width || size.height != height || switched {
            size = (UInt32(width), UInt32(height))
            surface.drawableSize = CGSize(width: width, height: height)
            print("Game output \(external ? "TV" : "iPhone") \(width)x\(height)")
        }
        CATransaction.commit()
        phone.canvas.isHidden = external
    }

    @objc private nonisolated func refreshPower() {
        Task { @MainActor in
            self.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            self.thermal = ProcessInfo.processInfo.thermalState
        }
    }

    func activate() {
        guard startupError == nil else { return }
        active = true
        refreshControllers()
        phone?.controls.cancelAll()
        refreshPower()
        UIApplication.shared.isIdleTimerDisabled = true
        if link == nil {
            let displayLink = CADisplayLink(target: self, selector: #selector(display))
            displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
            displayLink.add(to: .main, forMode: .common)
            link = displayLink
        }
        updateOutput()
        link?.isPaused = false
    }

    func suspend() {
        guard active else { return }
        active = false
        displayDue = false
        link?.isPaused = true
        UIApplication.shared.isIdleTimerDisabled = false
        phone?.controls.cancelAll()
        room.sendPad(BFInput())
        worker?.suspend()
    }

    func stop() {
        suspend()
        room.leave()
        link?.invalidate()
        link = nil
        worker?.stop()
        worker = nil
    }

    @objc private func audioInterruption(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let interruption = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if interruption == .began {
            suspend()
        } else if phone?.view.window?.windowScene?.activationState == .foregroundActive {
            activate()
        }
    }

    @objc private func display(_ link: CADisplayLink) {
        guard active, let phone, size.width > 0, size.height > 0 else { return }
        if inFlight {
            // Coalesce missed refreshes. A frame that narrowly misses its
            // interval need not wait another full 33 ms to sample new input.
            displayDue = true
            return
        }
        displayDue = false
        if changePending { updateOutput() }
        if worker == nil {
            worker = EngineWorker(layer: surface, complete: { [weak self] in self?.completed($0) },
                                  failure: { [weak self] in self?.failed($0) })
        }
        // The native lobby covers the game completely and handles its own
        // events. The guest still needs to release input in its leave menu.
        if room.open && !room.guest { return }
        #if targetEnvironment(simulator)
        if ready { GamepadProbe.shared?.step(phone.controls, now: link.timestamp) }
        #endif
        var input = phone.controls.read()
        if room.guest {
            room.sendPad(input)
            return
        }
        input.flags |= RenderPower.level(saver: phone.controls.batterySaver,
                                         lowPower: lowPower, thermal: thermal) << 2
        input.width = size.width
        input.height = size.height
        #if targetEnvironment(simulator)
        // Opt-in benchmark for a full grid including the host. Exercise
        // the same spawn controls and camera path as a local player.
        if room.hosting && CommandLine.arguments.contains("-SplitBenchmark") &&
            CommandLine.arguments.contains("-TestProfile") {
            if phone.controls.page.deploying && link.timestamp >= nextConfirm {
                input.tapped |= Command.confirm.pad(phone.controls.page)
                nextConfirm = link.timestamp + 0.65
            } else if phone.controls.page == .soldier {
                input.aimX = 0.18
            }
        }
        if CommandLine.arguments.contains("-FlightTest") && CommandLine.arguments.contains("-TestProfile") {
            if input.quickMatch == 1 { input.quickMatch = 4 }
            if phone.controls.page == .soldier { input.flags |= 16 }
        }
        Probe.shared.sample(input, external: television != nil)
        #endif
        inFlight = true
        var frame = room.prepare(input)
        frame.pads[0].width = size.width
        frame.pads[0].height = size.height
        worker?.submit(frame)
    }

    private func completed(_ result: MatchResult) {
        let state = result.states[0]
        inFlight = false
        launchCheck?.record(page: state.screen, width: size.width, height: size.height,
                            external: television != nil)
        if changePending { updateOutput() }
        if !ready {
            ready = true
            phone?.ready()
        }
        if lastScreen != state.screen {
            print("Game screen \(state.screen) at tick \(state.tick)")
            lastScreen = state.screen
        }
        if !room.guest { phone?.controls.update(state) }
        television?.showFlight(result, split: room.hosting, width: size.width, height: size.height)
        room.publish(result)
        if room.hosting && crop != result.cells[0].rect {
            crop = result.cells[0].rect
            updateOutput()
        }
        #if targetEnvironment(simulator)
        Probe.shared.capture(state)
        #endif
        if displayDue, let link { display(link) }
    }

    private func failed(_ error: String) {
        inFlight = false
        launchCheck?.report("Engine error — \(error.prefix(340))")
        startupError = error
        stop()
        phone?.showError(error)
        print("Engine error: \(error)")
    }
}

/// Optional, local-only smoke test used when installing a development build.
/// Record the first frame and a short timing sample for each game screen.
private final class LaunchCheck {
    private var lastPage: UInt32?
    private var lastOutput = false
    private var start = 0.0
    private var samples = 0

    init?() {
        guard CommandLine.arguments.contains("-CheckLaunch") else { return nil }
        report("Starting")
    }

    func record(page: UInt32, width: UInt32, height: UInt32, external: Bool) {
        guard lastPage != page || lastOutput != external || samples < 150 else { return }
        let now = CACurrentMediaTime()
        let output = "\(GamePage(rawValue: page)?.title ?? "Menu") on \(external ? "TV" : "iPhone") at \(width)×\(height)"
        if lastPage != page || lastOutput != external {
            lastPage = page
            lastOutput = external
            samples = 0
            start = now
            report("Rendered \(output)")
        } else {
            samples += 1
            if samples == 150 {
                report("Rendered \(output), " + String(format: "%.1f FPS over 150 frames", 150 / (now - start)))
            }
        }
    }

    func report(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date()))  \(message)\n"
        let file = URL.cachesDirectory.appending(path: "LaunchCheck.txt")
        DispatchQueue.global(qos: .utility).async {
            try? line.write(to: file, atomically: true, encoding: .utf8)
        }
    }
}
