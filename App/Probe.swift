#if targetEnvironment(simulator)
import Foundation
import QuartzCore
import GameController

/// Drive an actual GameController snapshot, including short button presses,
/// without a Bluetooth device on the simulator.
@MainActor
final class GamepadProbe {
    static let shared: GamepadProbe? = CommandLine.arguments.contains("-GamepadTest")
        && CommandLine.arguments.contains("-TestProfile") ? GamepadProbe() : nil
    let controller = GCController.withExtendedGamepad()
    private var page: GamePage?
    private var since: TimeInterval = 0
    private(set) var disconnected = false

    func step(_ view: TouchControllerView, now: TimeInterval) {
        guard !disconnected, let pad = controller.extendedGamepad else { return }
        if page != view.page {
            page = view.page
            since = now
        }
        let elapsed = now - since
        let press = (0.75...0.94).contains(elapsed)
        pad.buttonX.setValue(view.page == .title && press ? 1 : 0)
        pad.buttonA.setValue((view.page.deploying && press) || (view.page == .title && (1.2...1.4).contains(elapsed)) ? 1 : 0)
        if view.page == .soldier {
            let move = elapsed < 1.6
            pad.leftThumbstick.setValueForXAxis(0, yAxis: move ? 0.8 : 0)
            pad.rightThumbstick.setValueForXAxis(move ? 0.35 : 0, yAxis: 0)
            pad.rightTrigger.setValue(move ? 1 : 0)
            if elapsed > 10 {
                disconnected = true
                view.useControllers([])
            }
        }
    }
}


/// Local simulator diagnostics, opt in with -FrameLog. The saved CSV contains
/// game state and timing only. It is never included in a device build.
final class Probe {
    static let shared = Probe()
    private var file: FileHandle?
    private let start = CACurrentMediaTime()
    private var startFrame = 0.0
    private var input = BFInput()
    private var external = false

    private init() {
        guard CommandLine.arguments.contains("-FrameLog") else { return }
        let url = URL.cachesDirectory.appending(path: "frames.csv")
        do {
            try "seconds,screen,tick,external,width,height,flags,hp,ammo,reserve,secondary,weapon,slot,shots,x,y,z,yaw,pitch,held,tapped,lx,ly,rx,ry,dx,dy,frameMs\n".write(
                to: url, atomically: true, encoding: .utf8)
            file = try FileHandle(forWritingTo: url)
            try file?.seekToEnd()
        } catch {
            print("Can't open frame log: \(error)")
        }
    }

    func sample(_ input: BFInput, external: Bool) {
        guard file != nil else { return }
        self.input = input
        self.external = external
        startFrame = CACurrentMediaTime()
    }

    func capture(_ s: BFStatus) {
        guard let file else { return }
        let now = CACurrentMediaTime()
        let line = "\(now - start),\(s.screen),\(s.tick),\(external ? 1 : 0),\(input.width),\(input.height),\(s.flags),\(s.health),\(s.clip),\(s.reserve),\(s.secondary),\(s.weapon),\(s.secondarySlot),\(s.shots),\(s.x),\(s.y),\(s.z),\(s.yaw),\(s.pitch),\(input.held),\(input.tapped),\(input.moveX),\(input.moveY),\(input.aimX),\(input.aimY),\(input.yaw),\(input.pitch),\((now - startFrame) * 1000)\n"
        try? file.write(contentsOf: Data(line.utf8))
    }
}
#endif
