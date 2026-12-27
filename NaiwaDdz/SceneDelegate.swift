import UIKit

/// 从 iOS 27 SDK 开始，UIKit 强制要求 App 采用 UIScene 生命周期：
/// 没有 UIApplicationSceneManifest 的旧式 AppDelegate 窗口写法会在启动时被系统直接终止（黑屏后闪退）。
/// 这里负责创建主窗口并挂上 MainViewController，其余逻辑仍全部在 MainViewController 里。
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.backgroundColor = UIColor(red: 1.0, green: 0.973, blue: 0.906, alpha: 1.0)
        w.rootViewController = MainViewController()
        w.makeKeyAndVisible()
        window = w
    }
}