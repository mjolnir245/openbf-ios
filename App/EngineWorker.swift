import Foundation
import QuartzCore
import AVFoundation

/// The Rust renderer has thread affinity and builds large stack frames.
/// The main thread only hands off one input sample at a time, so slow loads
/// cannot leave a queue of stale gestures to replay once the match starts.
final class EngineWorker: @unchecked Sendable {
    private let lock = NSCondition()
    private var frame: MatchFrame?
    private var pendingCue: MenuCue?
    private var pauseRequested = false
    private var terminating = false
    private let layer: CAMetalLayer
    private let complete: (MatchResult) -> Void
    private let failure: (String) -> Void

    init(layer: CAMetalLayer, complete: @escaping (MatchResult) -> Void, failure: @escaping (String) -> Void) {
        self.layer = layer
        self.complete = complete
        self.failure = failure
        let thread = Thread { [self] in run() }
        thread.name = "OpenBF Engine"
        thread.stackSize = 16 * 1024 * 1024
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func submit(_ input: MatchFrame) {
        lock.lock()
        precondition(frame == nil, "Only one frame may be pending")
        frame = input
        lock.signal()
        lock.unlock()
    }

    // Coalesce rapid taps instead of replaying a backlog after loading.
    func play(_ cue: MenuCue) {
        lock.lock()
        if !pauseRequested { pendingCue = cue }
        lock.signal()
        lock.unlock()
    }

    func suspend() {
        lock.lock()
        pendingCue = nil
        pauseRequested = true
        lock.signal()
        lock.unlock()
    }

    func stop() {
        lock.lock()
        terminating = true
        lock.signal()
        lock.unlock()
    }

    private enum Task { case frame(MatchFrame), sound(MenuCue), pause, stop }

    private func next() -> Task {
        lock.lock()
        defer { lock.unlock() }
        while frame == nil && pendingCue == nil && !pauseRequested && !terminating { lock.wait() }
        if terminating { return .stop }
        if let cue = pendingCue {
            pendingCue = nil
            return .sound(cue)
        }
        if let input = frame {
            frame = nil
            return .frame(input)
        }
        pauseRequested = false
        return .pause
    }

    // Owned only by the engine thread. Keep short, overlapping cues alive.
    private var menuPlayers: [AVAudioPlayer] = []

    private func playFallback(_ data: Data, gain: Float, pitch: Float) -> Bool {
        menuPlayers.removeAll { !$0.isPlaying }
        guard let player = try? AVAudioPlayer(data: data) else { return false }
        player.volume = min(1, max(0, gain))
        player.enableRate = true
        player.rate = pitch
        guard player.play() else { return false }
        menuPlayers.append(player)
        return true
    }

    private func run() {
        var handle: UnsafeMutableRawPointer?
        var needsAudio = true
        defer { if let handle { autoreleasepool { bf_close(handle) } } }
        func reportFailure() {
            let message = bf_last_error().map { String(cString: $0) } ?? "Engine unavailable."
            DispatchQueue.main.async { [failure] in failure(message) }
        }
        var lastTask = CACurrentMediaTime()
        while true {
            let task = next()
            let now = CACurrentMediaTime()
            let elapsed = now - lastTask
            lastTask = now
            switch task {
            case .sound(let cue):
                guard let handle, !needsAudio else { continue }
                // Only age the menu clock ourselves while rendering is idle.
                let played = autoreleasepool {
                    bf_menu_sound(handle, cue.rawValue, elapsed > 0.1 ? Float(elapsed) : 0,
                                  Unmanaged.passUnretained(self).toOpaque()) { context, wav, length, gain, pitch in
                        guard let context, let wav else { return false }
                        let worker = Unmanaged<EngineWorker>.fromOpaque(context).takeUnretainedValue()
                        return worker.playFallback(Data(bytes: wav, count: Int(length)), gain: gain, pitch: pitch)
                    }
                }
                #if targetEnvironment(simulator)
                if CommandLine.arguments.contains("-FrameLog") {
                    NSLog("Menu cue \(cue) started=\(played)")
                }
                #endif
            case .stop:
                return
            case .pause:
                menuPlayers.removeAll()
                needsAudio = true
                if let handle, !autoreleasepool(invoking: { bf_suspend(handle) }) {
                    reportFailure()
                    return
                }
            case .frame(let frame):
                let input = frame.pads[0]
                var status = MatchResult()
                let ok = autoreleasepool { () -> Bool in
                    if needsAudio {
                        // Keep AVAudioSession's potentially blocking activation off the UI thread.
                        do {
                            let audio = AVAudioSession.sharedInstance()
                            if handle == nil { try audio.setCategory(.ambient, mode: .default) }
                            try audio.setActive(true)
                        } catch {
                            print("Audio session unavailable: \(error.localizedDescription)")
                        }
                        needsAudio = false
                    }
                    if handle == nil {
                        handle = bf_open(Unmanaged.passUnretained(layer).toOpaque(), input.width, input.height)
                    }
                    guard let handle else { return false }
                    return status.draw(handle, frame)
                }
                guard ok else {
                    reportFailure()
                    return
                }
                DispatchQueue.main.async { [complete, status] in complete(status) }
            }
        }
    }
}
