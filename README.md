# 奶娃斗地主 iOS 未签名 IPA

- 当前版本：1.5.10
- 壳：WKWebView 加载内置 1.5.10 资源，启动显示 Logo、进度条并播放「奶娃斗地主」启动语音。
- 启动页：只有一个进度百分比（右侧），修复左右各一个百分比、右侧固定 100% 的显示问题。
- 启动闪退：采用 UIScene 生命周期（SceneDelegate + Info.plist 的 UIApplicationSceneManifest），iOS 27 SDK 下也能正常启动。
- 更新提示：只保留打开软件时的更新提示。启动时先自动装热更新补丁；发现完整安装包更新时弹圆角弹窗，「立即更新」在软件内下载 IPA，下载完直接交给系统「用其他应用打开」安装，不跳浏览器。
- 最低版本：线上最新「强制更新」完整包的版本即最低版本，安装包内置版本低于它就必须更新到最新的完整包。
- 热更新：启动请求 `https://zhixi.dpdns.org/naiwa/api.php?action=versions`，热更新 zip 全平台通用（安卓端发布的 hot 包 iOS 会一起更新）。
- 未签名 IPA 由 GitHub Actions macOS 构建，产物在 `dist/NaiwaDdz-unsigned-1.5.10.ipa`。
- 安装需要自己用爱思助手 / 牛蛙助手 / 轻松签等工具自签。