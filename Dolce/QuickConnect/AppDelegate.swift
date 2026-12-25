import UIKit

/// SwiftUI does not give the actions of the app icon.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem { QuickConnect.shared.request(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        let isExternal = session.role == .windowExternalDisplayNonInteractive
        configuration.delegateClass = isExternal ? ExternalSceneDelegate.self : SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem) async -> Bool {
        QuickConnect.shared.request(item)
        return true
    }
}
