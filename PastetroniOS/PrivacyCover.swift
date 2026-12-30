import SwiftUI

/// Hides the history whenever the app is not in front, because iOS takes a picture for the app switcher
/// then. This is a window of its own, so that it also covers previews, menus and messages.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    private var cover: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = .alert + 1
        cover.rootViewController = UIHostingController(rootView: PrivacyCover())
        cover.isHidden = false
        self.cover = cover
    }

    func sceneDidBecomeActive(_ scene: UIScene) { cover?.isHidden = true }
    func sceneWillResignActive(_ scene: UIScene) { cover?.isHidden = false }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

private struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            Image(systemName: "clipboard").font(.largeTitle).foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }
}
