# 奶娃斗地主 iOS 未签名 IPA

- 游戏版本：1.3.3
- 壳：WKWebView 加载内置 1.3.3 资源，启动显示 Logo、进度条并播放「奶娃斗地主」启动语音。
- 热更新：启动请求 `https://zhixi.dpdns.org/naiwa/api.php?action=versions`，热更新 zip 全平台通用（安卓端发布的 hot 包 iOS 会一起更新）；强制更新只处理 `ios` / `general` 平台安装包。
- 未签名 IPA 由 GitHub Actions macOS 构建，产物在 `dist/NaiwaDdz-unsigned-1.3.3.ipa`。
- 安装需要自己用爱思助手 / 牛蛙助手 / 轻松签等工具自签。