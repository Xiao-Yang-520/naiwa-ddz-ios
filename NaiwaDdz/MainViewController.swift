import UIKit
import WebKit
import AVFoundation
import Security
import CryptoKit

final class MainViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private let bgColor = UIColor(red: 1.0, green: 0.973, blue: 0.906, alpha: 1.0)
    private let inkColor = UIColor(red: 0.42, green: 0.34, blue: 0.27, alpha: 1.0)
    private let orangeColor = UIColor(red: 1.0, green: 0.714, blue: 0.282, alpha: 1.0)

    private var splash: UIView!
    private var gradientLayer: CAGradientLayer!
    private var logoView: UIImageView!
    private var progressView: UIProgressView!
    private var statusLabel: UILabel!
    private var versionLabel: UILabel!
    private var splashWeb: WKWebView?
    private var updatePopup: UpdatePopupView?
    private var ipaDownload: IpaDownloader?
    private var webView: WKWebView?
    private var bootPlayer: AVAudioPlayer?
    private var currentIndexURL: URL?
    private var revealed = false
    private var pickRequestId = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bgColor
        setupSplashWeb()
        playSplashIntro()
        startUpdateCheck()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutSplash()
        webView?.frame = view.bounds
        updateInsets()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateInsets()
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

    /// 最新的底部进度加载页（和网页版一致），替换掉旧的原生检测资源界面
    private func setupSplashWeb() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let wv = WKWebView(frame: view.bounds, configuration: cfg)
        wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wv.isOpaque = false
        wv.backgroundColor = bgColor
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(wv)
        splashWeb = wv
        if let res = Bundle.main.resourceURL {
            let www = res.appendingPathComponent("www")
            let u = www.appendingPathComponent("splash.html")
            if FileManager.default.fileExists(atPath: u.path) {
                wv.loadFileURL(u, allowingReadAccessTo: www)
            }
        }
    }

    private func evalSplash(_ js: String) {
        DispatchQueue.main.async { [weak self] in
            self?.splashWeb?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func jsQuote(_ s: String) -> String {
        return s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private func setupSplash() {
        splash = UIView(frame: view.bounds)
        splash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(splash)

        gradientLayer = CAGradientLayer()
        gradientLayer.colors = [
            UIColor(red: 1.0, green: 0.973, blue: 0.906, alpha: 1.0).cgColor,
            UIColor(red: 1.0, green: 0.918, blue: 0.784, alpha: 1.0).cgColor
        ]
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 0)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 1)
        splash.layer.insertSublayer(gradientLayer, at: 0)

        logoView = UIImageView()
        logoView.contentMode = .scaleAspectFit
        if let res = Bundle.main.resourceURL {
            let p = res.appendingPathComponent("www/images/logo.png").path
            logoView.image = UIImage(contentsOfFile: p)
        }
        splash.addSubview(logoView)

        progressView = UIProgressView(progressViewStyle: .default)
        progressView.trackTintColor = UIColor(red: 1.0, green: 0.902, blue: 0.749, alpha: 1.0)
        progressView.progressTintColor = orangeColor
        progressView.progress = 0.04
        splash.addSubview(progressView)

        statusLabel = UILabel()
        statusLabel.text = "正在检查版本号…"
        statusLabel.textColor = inkColor
        statusLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2
        splash.addSubview(statusLabel)

        versionLabel = UILabel()
        versionLabel.text = "v\(HotUpdater.activeVersion())"
        versionLabel.textColor = UIColor(red: 0.753, green: 0.690, blue: 0.620, alpha: 1.0)
        versionLabel.font = UIFont.systemFont(ofSize: 11, weight: .regular)
        versionLabel.textAlignment = .center
        splash.addSubview(versionLabel)
    }

    private func layoutSplash() {
        splashWeb?.frame = view.bounds
        guard splash != nil else { return }
        let w = view.bounds.width
        let h = view.bounds.height
        splash.frame = view.bounds
        gradientLayer.frame = splash.bounds

        let lw: CGFloat = min(228, w * 0.35)
        let lh: CGFloat = lw * 155.0 / 228.0
        let statusH: CGFloat = 36
        let totalH = lh + 18 + 7 + 12 + statusH + 28 + 16
        let top = max(14, (h - totalH) / 2 - 6)

        logoView.frame = CGRect(x: (w - lw) / 2, y: top, width: lw, height: lh)
        progressView.frame = CGRect(x: (w - 212) / 2, y: logoView.frame.maxY + 18, width: 212, height: 7)
        statusLabel.frame = CGRect(x: 20, y: progressView.frame.maxY + 12, width: w - 40, height: statusH)
        versionLabel.frame = CGRect(x: 20, y: statusLabel.frame.maxY + 28, width: w - 40, height: 16)
    }

    private func playSplashIntro() {
        // 启动语音「奶娃斗地主」
        if let u = Bundle.main.url(forResource: "boot_voice", withExtension: "wav") {
            bootPlayer = try? AVAudioPlayer(contentsOf: u)
            bootPlayer?.volume = 1.0
            bootPlayer?.prepareToPlay()
            bootPlayer?.play()
        }
    }

    private func startUpdateCheck() {
        HotUpdater.run(progress: { [weak self] text, pct in
            guard let self = self else { return }
            let safe = self.jsQuote(text)
            let v = max(4, min(100, pct))
            self.evalSplash("window.__splashProgress && window.__splashProgress('\(safe)', \(v))")
        }, done: { [weak self] result in
            self?.handleUpdate(result)
        })
    }

    /// 用户在可选更新弹窗里点了「暂不更新」：跳过完整安装包检查，只做热更新并进入游戏
    private func startHotOnlyCheck() {
        HotUpdater.runHotOnly(progress: { [weak self] text, pct in
            guard let self = self else { return }
            let safe = self.jsQuote(text)
            let v = max(4, min(100, pct))
            self.evalSplash("window.__splashProgress && window.__splashProgress('\(safe)', \(v))")
        }, done: { [weak self] result in
            self?.handleUpdate(result)
        })
    }

    private func handleUpdate(_ res: HotResult) {
        if res.hasApkUpdate {
            // 打开软件发现有新版本：弹圆角更新弹窗（补丁已经在启动进度条里自动装好，不弹这个）
            showUpdatePopup(res)
            return
        }
        evalSplash("window.__splashDone && window.__splashDone('\(jsQuote(res.versionName))')")
        guard let url = res.indexURL else {
            return
        }
        loadGame(indexURL: url, version: res.versionName)
    }

    private func showUpdatePopup(_ res: HotResult) {
        updatePopup?.removeFromSuperview()
        let pop = UpdatePopupView(latest: res.forceVersion, current: HotUpdater.bundledVersion(), notes: res.notes, mandatory: res.forceUpdate)
        pop.frame = view.bounds
        pop.onUpdate = { [weak self] in self?.startIpaDownload(res) }
        pop.onLater = { [weak self] in
            guard let self = self else { return }
            self.updatePopup?.removeFromSuperview()
            self.updatePopup = nil
            self.startHotOnlyCheck()
        }
        view.addSubview(pop)
        updatePopup = pop
    }

    /// 点「立即更新」：在软件内把完整安装包（IPA）下载好，下完直接弹出系统「用其他应用打开」去安装（不跳浏览器 / 不打网址）
    private func startIpaDownload(_ res: HotResult) {
        guard let pop = updatePopup else { return }
        guard let u = URL(string: res.forceURL) else {
            pop.setFailed("更新地址无效，请稍后重试")
            return
        }
        let fm = FileManager.default
        let docs = (try? fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? fm.temporaryDirectory
        let dir = docs.appendingPathComponent("update", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        let dest = dir.appendingPathComponent("naiwa-v" + res.forceVersion + ".ipa")
        pop.setDownloading()
        let dl = IpaDownloader()
        ipaDownload = dl
        dl.start(url: u, dest: dest, progress: { [weak pop] pct in
            pop?.setProgress(pct)
        }, done: { [weak self] ok, fileURL in
            guard let self = self else { return }
            self.ipaDownload = nil
            if ok, let f = fileURL {
                self.updatePopup?.setDone()
                self.shareDownloadedFile(f)
            } else {
                self.updatePopup?.setFailed("下载失败，请检查网络后重试")
            }
        })
    }

    private func shareDownloadedFile(_ url: URL) {
        let ac = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pc = ac.popoverPresentationController {
            pc.sourceView = view
            pc.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            pc.permittedArrowDirections = []
        }
        present(ac, animated: true, completion: nil)
    }

    // MARK: - 设备 ID / 设备名称

    /// 钥匙串读写：卸载重装后仍然保留，账号（设备 ID）不会丢
    private func keychainGet(_ account: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.naiwa.ddz.device",
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        let st = SecItemCopyMatching(q as CFDictionary, &out)
        guard st == errSecSuccess, let d = out as? Data, let s = String(data: d, encoding: .utf8) else { return nil }
        return s
    }

    private func keychainSet(_ account: String, _ value: String) {
        let data = value.data(using: .utf8) ?? Data()
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.naiwa.ddz.device",
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    /// 设备 ID：优先钥匙串（删了 App 再装也不变）；没有就按 IDFV 派生后写进钥匙串
    private func loadDeviceId() -> String {
        let account = "device_id"
        if let saved = keychainGet(account), saved.count >= 16 {
            UserDefaults.standard.set(saved, forKey: "naier_device_id")
            return saved
        }
        if let cached = UserDefaults.standard.string(forKey: "naier_device_id"), cached.count >= 16 {
            keychainSet(account, cached)
            return cached
        }
        var raw = ""
        if let idfv = UIDevice.current.identifierForVendor?.uuidString {
            raw = "naiwa-ios-v1|" + idfv.replacingOccurrences(of: "-", with: "").lowercased()
        }
        if raw.isEmpty { raw = UUID().uuidString }
        let id = raw.sha256Hex()
        keychainSet(account, id)
        UserDefaults.standard.set(id, forKey: "naier_device_id")
        return id
    }

    /// 设备名称：iPhone 16 Pro Max / iPad Pro 之类，给登录页「账号信息」展示
    private func deviceName() -> String {
        var sys = utsname()
        uname(&sys)
        let machine = withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        if let name = Self.modelNames[machine] { return name }
        if machine.hasPrefix("iPhone") { return "iPhone" }
        if machine.hasPrefix("iPad") { return "iPad" }
        return UIDevice.current.model
    }

    private static let modelNames: [String: String] = [
        "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus", "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus", "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,5": "iPhone 16e",
        "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone 17 Pro", "iPhone18,5": "iPhone 17 Pro Max",
        "iPad13,1": "iPad Air 4", "iPad13,2": "iPad Air 4", "iPad12,1": "iPad 9", "iPad12,2": "iPad 9",
        "iPad14,8": "iPad Air 11", "iPad14,9": "iPad Air 11", "iPad16,3": "iPad Pro 11", "iPad16,4": "iPad Pro 11",
    ]

    // MARK: - 原生相册选图（自定义头像）

    private func openPhotoPicker(reqId: String) {
        pickRequestId = reqId
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = false
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true, completion: nil)
        let reqId = pickRequestId
        pickRequestId = ""
        let img = (info[.originalImage] as? UIImage) ?? (info[.editedImage] as? UIImage)
        guard let image = img, let dataUrl = Self.dataURLForAvatar(image) else {
            sendImageResult(id: reqId, dataUrl: "")
            return
        }
        sendImageResult(id: reqId, dataUrl: dataUrl)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
        let reqId = pickRequestId
        pickRequestId = ""
        sendImageResult(id: reqId, dataUrl: "")
    }

    private func sendImageResult(id: String, dataUrl: String) {
        guard !id.isEmpty else { return }
        let safeId = jsQuote(id)
        let safeUrl = jsQuote(dataUrl)
        webView?.evaluateJavaScript("window.__naierImageCallback && window.__naierImageCallback('\(safeId)','\(safeUrl)');", completionHandler: nil)
    }

    /// 头像压缩成 512px 以内的 JPEG dataURL，避免内存过大
    private static func dataURLForAvatar(_ image: UIImage) -> String? {
        let maxSide: CGFloat = 512
        let w = image.size.width, h = image.size.height
        let scale = min(1, maxSide / max(w, h))
        let size = CGSize(width: w * scale, height: h * scale)
        UIGraphicsBeginImageContextWithOptions(size, false, 1)
        image.draw(in: CGRect(origin: .zero, size: size))
        let small = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        guard let data = small?.jpegData(compressionQuality: 0.9) else { return nil }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }

    private func loadGame(indexURL: URL, version: String) {
        if let old = webView {
            old.configuration.userContentController.removeScriptMessageHandler(forName: "naier")
            old.removeFromSuperview()
            webView = nil
        }
        currentIndexURL = indexURL
        let deviceId = loadDeviceId()
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let ucc = WKUserContentController()
        ucc.add(self, name: "naier")
        let bridge = """
        window.__naierInsets = window.__naierInsets || {left:0,top:0,right:0,bottom:0};
        window.NaierBridge = {
          getInsets: function(){ try { return JSON.stringify(window.__naierInsets || {left:0,top:0,right:0,bottom:0}); } catch(e) { return '{"left":0,"top":0,"right":0,"bottom":0}'; } },
          getVersion: function(){ return "\(version)"; },
          getShellVersion: function(){ return "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? version)"; },
          getDeviceId: function(){ return "\(deviceId)"; },
          getDeviceName: function(){ return "\(jsQuote(deviceName()))"; },
          pickImage: function(id){ try { window.webkit.messageHandlers.naier.postMessage({type:'pick', id:String(id||'')}); } catch(e){} },
          applyHotUpdate: function(url, ver){ try { window.webkit.messageHandlers.naier.postMessage({type:'hot', url:String(url||''), version:String(ver||'')}); } catch(e){} },
          installApk: function(url, ver, notes){ try { window.webkit.messageHandlers.naier.postMessage({type:'apk', url:String(url||''), version:String(ver||''), notes:String(notes||'')}); } catch(e){} },
          share: function(title){ try { window.webkit.messageHandlers.naier.postMessage({type:'share', title:String(title||'')}); } catch(e){} },
          repairResources: function(){ try { window.webkit.messageHandlers.naier.postMessage({type:'repair'}); } catch(e){} },
          httpRequest: function(id, method, url, headersJson, body){ try { window.webkit.messageHandlers.naier.postMessage({type:'http', id:String(id||''), method:String(method||'GET'), url:String(url||''), headers:String(headersJson||'{}'), body:String(body||'')}); } catch(e){} }
        };
        """
        ucc.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        cfg.userContentController = ucc

        let wv = WKWebView(frame: view.bounds, configuration: cfg)
        wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.isOpaque = false
        wv.backgroundColor = bgColor
        wv.isMultipleTouchEnabled = true
        view.insertSubview(wv, at: 0)
        webView = wv
        wv.loadFileURL(indexURL, allowingReadAccessTo: indexURL.deletingLastPathComponent())
        updateInsets()

        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak self] in
            self?.revealGame()
        }
    }

    private func updateInsets() {
        guard let wv = webView else { return }
        let ins = view.safeAreaInsets
        let js = String(format: "window.__naierInsets = {left:%.1f,top:%.1f,right:%.1f,bottom:%.1f};", Double(ins.left), Double(ins.top), Double(ins.right), Double(ins.bottom))
        wv.evaluateJavaScript(js, completionHandler: nil)
    }

    private func revealGame() {
        if revealed { return }
        revealed = true
        if let s = splash { s.isHidden = true }
        guard let sw = splashWeb, !sw.isHidden else { return }
        UIView.animate(withDuration: 0.28, animations: {
            sw.alpha = 0
        }, completion: { _ in
            sw.isHidden = true
            sw.alpha = 1
        })
    }

    // MARK: - WebView delegates

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updateInsets()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in self?.updateInsets() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in self?.updateInsets() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) { [weak self] in
            self?.revealGame()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        revealGame()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        revealGame()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if let u = currentIndexURL {
            webView.loadFileURL(u, allowingReadAccessTo: u.deletingLastPathComponent())
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = navigationAction.request.url, !u.isFileURL {
            if u.scheme == "http" || u.scheme == "https" {
                UIApplication.shared.open(u, options: [:], completionHandler: nil)
            }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: "提示", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default) { _ in completionHandler() })
        present(alert, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: "提示", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true, completion: nil)
    }

    // MARK: - Bridge messages

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name != "naier" { return }
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        if type == "share" {
            let title = (body["title"] as? String) ?? "奶娃斗地主"
            let ac = UIActivityViewController(activityItems: [title], applicationActivities: nil)
            if let pop = ac.popoverPresentationController {
                pop.sourceView = view
                pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
                pop.permittedArrowDirections = []
            }
            present(ac, animated: true, completion: nil)
            return
        }
        if type == "repair" {
            // 资源缺失：清掉热更新目录，重新走启动更新流程下载完整资源包
            HotUpdater.clearHot()
            webView?.isHidden = true
            revealed = false
            if let sw = splashWeb {
                sw.isHidden = false
                sw.alpha = 1
                if let res = Bundle.main.resourceURL {
                    let www = res.appendingPathComponent("www")
                    let u = www.appendingPathComponent("splash.html")
                    if FileManager.default.fileExists(atPath: u.path) {
                        sw.loadFileURL(u, allowingReadAccessTo: www)
                    }
                }
            }
            evalSplash("window.__splashProgress && window.__splashProgress('正在检查文件…', 6)")
            startUpdateCheck()
            return
        }
        if type == "pick" {
            let rid = (body["id"] as? String) ?? ""
            openPhotoPicker(reqId: rid)
            return
        }
        if type == "hot" {
            // 游戏内点「立即更新」：装补丁后直接重载页面
            let u = (body["url"] as? String) ?? ""
            let ver = (body["version"] as? String) ?? ""
            HotUpdater.applyPatch(url: u, version: ver) { [weak self] newIndex in
                guard let self = self else { return }
                if let idx = newIndex {
                    self.currentIndexURL = idx
                    self.webView?.loadFileURL(idx, allowingReadAccessTo: idx.deletingLastPathComponent())
                } else {
                    let alert = UIAlertController(title: "补丁更新失败", message: "稍后重试，或下次启动游戏时自动更新。", preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "知道了", style: .default, handler: nil))
                    self.present(alert, animated: true, completion: nil)
                }
            }
            return
        }
        if type == "apk" {
            let u = (body["url"] as? String) ?? ""
            if let url = URL(string: u) { UIApplication.shared.open(url, options: [:], completionHandler: nil) }
            return
        }
        if type == "http" {
            let reqId = (body["id"] as? String) ?? ""
            let method = (body["method"] as? String) ?? "GET"
            let url = (body["url"] as? String) ?? ""
            let headers = (body["headers"] as? String) ?? "{}"
            let reqBody = (body["body"] as? String) ?? ""
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let r = NetClient.shared.request(method: method, url: url, body: reqBody, headersJson: headers)
                DispatchQueue.main.async {
                    self?.sendHttpCallback(id: reqId, status: r.status, body: r.body, error: r.error)
                }
            }
        }
    }

    private func sendHttpCallback(id: String, status: Int, body: String, error: String?) {
        var obj: [String: Any] = ["status": status, "body": body]
        if let e = error, !e.isEmpty { obj["error"] = e }
        guard let data = try? JSONSerialization.data(withJSONObject: obj), let json = String(data: data, encoding: .utf8) else { return }
        let safeId = id.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let js = "window.__naierHttpCallback && window.__naierHttpCallback(\"\(safeId)\", \(json));"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    deinit {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "naier")
    }
}

extension String {
    /// SHA-256（十六进制小写），用于按 IDFV 派生稳定的设备 ID
    func sha256Hex() -> String {
        let dig = SHA256.hash(data: Data(self.utf8))
        return dig.map { String(format: "%02x", $0) }.joined()
    }
}
