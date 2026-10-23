import UIKit

/// Einstiegspunkt der App.
///
/// Die App nutzt kein Storyboard: das Fenster wird hier erzeugt und mit
/// `MainViewController` gefuellt. Das haelt die Projektdatei (XcodeGen)
/// frei von Storyboard-Abhaengigkeiten.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = MainViewController()
        window.backgroundColor = .black
        window.makeKeyAndVisible()
        self.window = window

        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        // Der Videofeed laeuft im Hintergrund nicht weiter - das spart Strom
        // und der Pilot hat die Drohne ohnehin am RC im Griff.
        NotificationCenter.default.post(name: .droneGuardAppDidEnterBackground, object: nil)
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        NotificationCenter.default.post(name: .droneGuardAppWillEnterForeground, object: nil)
    }
}

/// Eigene Benachrichtigungen, damit der Bildschirm-Controller nicht ueber
/// Delegate-Kopplungen eng verdrahtet wird.
extension Notification.Name {
    static let droneGuardAppDidEnterBackground = Notification.Name("de.droneguard.appDidEnterBackground")
    static let droneGuardAppWillEnterForeground = Notification.Name("de.droneguard.appWillEnterForeground")
}
