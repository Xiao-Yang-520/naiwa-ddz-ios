import UIKit
import WebKit
import AVFoundation

final class MainViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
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
    private var webView: WKWebView?
    private var bootPlayer: AVAudioPlayer?
    private var currentIndexURL: URL?
    private var revealed = false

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

    private func handleUpdate(_ res: HotResult) {
        if res.forceUpdate {
            evalSplash("window.__splashForce && window.__splashForce('\(jsQuote(res.forceVersion))')")
            showForceUpdate(res)
            return
        }
        evalSplash("window.__splashDone && window.__splashDone('\(jsQuote(res.versionName))')")
        guard let url = res.indexURL else {
            evalSplash("window.__splashDone && window.__splashDone('\(jsQuote(res.versionName))')")
            return
        }
        loadGame(indexURL: url, version: res.versionName)
    }

    private func showForceUpdate(_ res: HotResult) {
        let notes = res.notes.isEmpty ? "需要更新到最新版本才能继续游戏" : res.notes
        let msg = notes + "\n\n当前版本 v\(HotUpdater.bundledVersion())\n最新版本 v\(res.forceVersion)\n点击「立即更新」下载安装包，安装完成后再回来进入游戏。"
        let alert = UIAlertController(title: "发现新版本 v\(res.forceVersion)", message: msg, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "立即更新", style: .default) { _ in
            if let u = URL(string: res.forceURL) {
                UIApplication.shared.open(u, options: [:], completionHandler: nil)
            }
        })
        present(alert, animated: true, completion: nil)
    }

    private func loadDeviceId() -> String {
        let key = "naier_device_id"
        if let id = UserDefaults.standard.string(forKey: key), id.count >= 16 { return id }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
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
          getDeviceId: function(){ return "\(deviceId)"; },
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
