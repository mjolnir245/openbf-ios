import UIKit

@main
final class Application: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        var dir = URL.applicationSupportDirectory.appending(path: "OpenBF", directoryHint: .isDirectory)
        #if targetEnvironment(simulator)
        if CommandLine.arguments.contains("-TestProfile") {
            dir = URL.cachesDirectory.appending(path: "OpenBF-Tests", directoryHint: .isDirectory)
        }
        #endif
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            GameSession.shared.startupError = "Couldn’t open game saves. \(error.localizedDescription)"
        }
        setenv("OPENBF_DATA_DIR", dir.path, 1)
        setenv("OPENBF_DEV", "0", 1)
        setenv("OPENBF_SESSION_STATS", "0", 1)
        setenv("OPENBF_BLACKBOX", "0", 1)
        setenv("OPENBF_MATCHLOG", "0", 1)
        setenv("OPENBF_FRAME_RECORD", "0", 1)
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // iOS 17–26 asks the app delegate to configure a connected display.
        // iOS 27 gets the configuration from the phone's scene accessory.
        if session.role == .windowExternalDisplayNonInteractive {
            return TelevisionScene.configuration()
        }
        let config = UISceneConfiguration(name: "Phone", sessionRole: session.role)
        config.delegateClass = PhoneScene.self
        return config
    }

    func applicationWillTerminate(_ application: UIApplication) {
        GameSession.shared.stop()
    }
}

final class PhoneScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let phone = PhoneController()
        window.rootViewController = phone
        self.window = window
        window.makeKeyAndVisible()
        GameSession.shared.connect(phone)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        GameSession.shared.activate()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        GameSession.shared.suspend()
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        GameSession.shared.disconnect(window?.rootViewController as? PhoneController)
        window = nil
    }
}

final class TelevisionScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    static func configuration() -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Game Display", sessionRole: .windowExternalDisplayNonInteractive)
        config.delegateClass = TelevisionScene.self
        return config
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let television = TelevisionController()
        window.rootViewController = television
        self.window = window
        window.isHidden = false
        GameSession.shared.connect(television)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        if let tv = window?.rootViewController as? TelevisionController {
            GameSession.shared.connect(tv)
        }
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        GameSession.shared.disconnect(window?.rootViewController as? TelevisionController)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        GameSession.shared.disconnect(window?.rootViewController as? TelevisionController)
        window = nil
    }
}

final class TelevisionController: UIViewController {
    private let pilots = (0..<4).map { _ in FlightReadout() }

    func showFlight(_ result: MatchResult, split: Bool, width: UInt32, height: UInt32) {
        let bounds = view.bounds
        for (i, hud) in pilots.enumerated() {
            let state = result.states[i]
            guard state.screen == GamePage.flight.rawValue, split || i == 0 else {
                hud.isHidden = true
                continue
            }
            let cell = split ? result.cells[i].rect.applying(CGAffineTransform(
                scaleX: bounds.width / CGFloat(width), y: bounds.height / CGFloat(height))) : bounds
            guard !cell.isEmpty else { hud.isHidden = true; continue }
            if hud.superview == nil { view.addSubview(hud) }
            let k = min(cell.width / 850, cell.height / 414)
            hud.frame = CGRect(x: cell.minX + 18 * k, y: cell.minY + 16 * k, width: 290 * k, height: 60 * k)
            hud.update(state)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
    }
    override var prefersStatusBarHidden: Bool { true }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        GameSession.shared.updateOutput()
    }
}

final class PhoneController: UIViewController {
    let controls = TouchControllerView()
    let canvas = UIView()
    private let loading = UIStackView()
    private let message = UILabel()
    private let spinner = UIActivityIndicatorView(style: .large)
    private var accessory: AnyObject?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.017, green: 0.04, blue: 0.075, alpha: 1)
        for v in [canvas, controls] {
            v.frame = view.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(v)
        }
        controls.isHidden = true
        loading.axis = .vertical
        loading.spacing = 16
        loading.alignment = .center
        loading.translatesAutoresizingMaskIntoConstraints = false
        message.text = "Starting OpenBF Mobile"
        message.numberOfLines = 0
        message.textAlignment = .center
        message.font = .systemFont(ofSize: 17, weight: .semibold)
        message.textColor = .white
        spinner.color = UIColor(red: 0.53, green: 0.89, blue: 1, alpha: 1)
        loading.addArrangedSubview(spinner)
        loading.addArrangedSubview(message)
        view.addSubview(loading)
        NSLayoutConstraint.activate([
            loading.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loading.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            loading.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.8)
        ])
        spinner.startAnimating()
        if #available(iOS 27.0, *) {
            let tv = UISceneAccessory.externalNonInteractive(sceneConfiguration: TelevisionScene.configuration())
            accessory = registerSceneAccessory(tv)
        }
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        GameSession.shared.updateOutput()
    }

    func ready() {
        spinner.stopAnimating()
        loading.isHidden = true
        controls.isHidden = false
    }

    func showError(_ error: String) {
        spinner.stopAnimating()
        controls.isHidden = true
        canvas.isHidden = true
        message.text = String(error.prefix(340))
        loading.isHidden = false
    }
}
