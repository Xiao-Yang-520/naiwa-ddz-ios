import UIKit

/// 打开软件发现新版本时的圆角更新弹窗：
/// - 强制更新：只有「立即更新」按钮，不能关闭
/// - 普通完整包更新：多一个「暂不更新」
/// 点「立即更新」后弹窗内直接显示下载进度，下载完成后交给系统分享面板去安装（不跳浏览器 / 不打网址）
final class UpdatePopupView: UIView {
    var onUpdate: (() -> Void)?
    var onLater: (() -> Void)?

    private let card = UIView()
    private let track = UIView()
    private let progressWrap = UIStackView()
    private let progressFill = UIView()
    private let progressLabel = UILabel()
    private let updateBtn = UIButton(type: .custom)
    private let updateGrad = CAGradientLayer()
    private let laterBtn = UIButton(type: .system)
    private var fillWidthConstraint: NSLayoutConstraint?

    init(latest: String, current: String, notes: String, mandatory: Bool) {
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.05, alpha: 0.55)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let ink = UIColor(red: 0.353, green: 0.275, blue: 0.212, alpha: 1.0)
        let orangeDark = UIColor(red: 0.753, green: 0.388, blue: 0.102, alpha: 1.0)
        let soft = UIColor(red: 0.541, green: 0.463, blue: 0.376, alpha: 1.0)

        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor(red: 1.0, green: 0.988, blue: 0.960, alpha: 1.0)
        card.layer.cornerRadius = 26
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(red: 0.94, green: 0.873, blue: 0.753, alpha: 1.0).cgColor
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.28
        card.layer.shadowRadius = 24
        card.layer.shadowOffset = CGSize(width: 0, height: 10)
        addSubview(card)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        // 标题
        let title = UILabel()
        title.text = (mandatory ? "需要更新到 v" : "发现新版本 v") + latest
        title.font = UIFont.boldSystemFont(ofSize: 21)
        title.textColor = ink
        title.textAlignment = .center
        title.numberOfLines = 0
        stack.addArrangedSubview(title)

        // 版本对比
        let ver = UILabel()
        ver.text = "当前版本 v" + current + "   →   最新 v" + latest
        ver.font = UIFont.boldSystemFont(ofSize: 13)
        ver.textColor = orangeDark
        ver.textAlignment = .center
        ver.numberOfLines = 0
        stack.addArrangedSubview(ver)
        stack.setCustomSpacing(12, after: ver)

        // 更新说明
        let notesLabel = UILabel()
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        notesLabel.text = trimmed.isEmpty ? "修复已知问题，优化游戏体验。" : trimmed
        notesLabel.font = UIFont.systemFont(ofSize: 13.5)
        notesLabel.textColor = soft
        notesLabel.textAlignment = .center
        notesLabel.numberOfLines = 4
        stack.addArrangedSubview(notesLabel)
        notesLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // 下载进度（点「立即更新」后才显示）
        progressWrap.axis = .vertical
        progressWrap.alignment = .fill
        progressWrap.spacing = 6
        progressWrap.isHidden = true

        track.backgroundColor = UIColor(red: 0.953, green: 0.894, blue: 0.788, alpha: 1.0)
        track.layer.cornerRadius = 4
        track.clipsToBounds = true
        track.translatesAutoresizingMaskIntoConstraints = false
        track.heightAnchor.constraint(equalToConstant: 8).isActive = true

        progressFill.backgroundColor = UIColor(red: 1.0, green: 0.604, blue: 0.235, alpha: 1.0)
        progressFill.layer.cornerRadius = 4
        progressFill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(progressFill)
        NSLayoutConstraint.activate([
            progressFill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            progressFill.topAnchor.constraint(equalTo: track.topAnchor),
            progressFill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
        ])
        let fw = progressFill.widthAnchor.constraint(equalToConstant: 0)
        fw.isActive = true
        fillWidthConstraint = fw

        progressLabel.text = "正在下载安装包 0%"
        progressLabel.font = UIFont.systemFont(ofSize: 12.5)
        progressLabel.textColor = soft
        progressLabel.textAlignment = .center
        progressWrap.addArrangedSubview(track)
        progressWrap.addArrangedSubview(progressLabel)
        stack.addArrangedSubview(progressWrap)
        progressWrap.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.setCustomSpacing(14, after: notesLabel)

        // 主按钮「立即更新」
        updateBtn.setTitle("立即更新", for: .normal)
        updateBtn.setTitleColor(.white, for: .normal)
        updateBtn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16.5)
        updateBtn.translatesAutoresizingMaskIntoConstraints = false
        updateBtn.layer.cornerRadius = 24
        updateBtn.layer.masksToBounds = true
        updateBtn.heightAnchor.constraint(equalToConstant: 48).isActive = true
        updateGrad.colors = [
            UIColor(red: 1.0, green: 0.788, blue: 0.420, alpha: 1.0).cgColor,
            UIColor(red: 1.0, green: 0.541, blue: 0.165, alpha: 1.0).cgColor,
        ]
        updateGrad.startPoint = CGPoint(x: 0, y: 0.5)
        updateGrad.endPoint = CGPoint(x: 1, y: 0.5)
        updateGrad.cornerRadius = 24
        updateBtn.layer.insertSublayer(updateGrad, at: 0)
        updateBtn.addTarget(self, action: #selector(tapUpdate), for: .touchUpInside)
        updateBtn.addTarget(self, action: #selector(btnDown), for: [.touchDown, .touchDragEnter])
        updateBtn.addTarget(self, action: #selector(btnUp), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        stack.addArrangedSubview(updateBtn)
        updateBtn.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.setCustomSpacing(16, after: progressWrap)

        // 次要按钮「暂不更新」（只有非强制更新才有）
        laterBtn.setTitle("暂不更新", for: .normal)
        laterBtn.setTitleColor(UIColor(red: 0.541, green: 0.416, blue: 0.259, alpha: 1.0), for: .normal)
        laterBtn.titleLabel?.font = UIFont.systemFont(ofSize: 14)
        laterBtn.addTarget(self, action: #selector(tapLater), for: .touchUpInside)
        laterBtn.isHidden = mandatory
        stack.addArrangedSubview(laterBtn)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -56),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -22),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
        ])
        let cw = card.widthAnchor.constraint(equalToConstant: 440)
        cw.priority = UILayoutPriority(999)
        cw.isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateGrad.frame = updateBtn.bounds
    }

    /// 点了「立即更新」：按钮变灰不能点，显示进度条
    func setDownloading() {
        progressWrap.isHidden = false
        layoutIfNeeded()
        fillWidthConstraint?.constant = 0
        progressLabel.text = "正在下载安装包 0%"
        updateBtn.isEnabled = false
        updateBtn.alpha = 0.62
        updateBtn.setTitle("正在下载…", for: .normal)
        laterBtn.isHidden = true
    }

    /// 下载进度 0~100
    func setProgress(_ pct: Int) {
        let p = max(0, min(100, pct))
        layoutIfNeeded()
        fillWidthConstraint?.constant = track.bounds.width * CGFloat(p) / 100.0
        progressLabel.text = "正在下载安装包 " + String(p) + "%"
        layoutIfNeeded()
    }

    /// 下载失败：恢复按钮可点
    func setFailed(_ msg: String) {
        updateBtn.isEnabled = true
        updateBtn.alpha = 1
        updateBtn.setTitle("重新更新", for: .normal)
        progressLabel.text = msg
    }

    /// 下载完成，正在打开安装
    func setDone() {
        layoutIfNeeded()
        fillWidthConstraint?.constant = track.bounds.width
        progressLabel.text = "下载完成，正在打开安装…"
        updateBtn.setTitle("下载完成，正在安装…", for: .normal)
        layoutIfNeeded()
    }

    @objc private func tapUpdate() {
        onUpdate?()
    }

    @objc private func tapLater() {
        onLater?()
    }

    @objc private func btnDown() {
        UIView.animate(withDuration: 0.08, animations: {
            self.updateBtn.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
            self.updateBtn.alpha = 0.9
        })
    }

    @objc private func btnUp() {
        UIView.animate(withDuration: 0.12, animations: {
            self.updateBtn.transform = .identity
            self.updateBtn.alpha = self.updateBtn.isEnabled ? 1 : 0.62
        })
    }
}

/// 在软件内下载完整安装包（IPA），带进度回调
final class IpaDownloader: NSObject, URLSessionDownloadDelegate {
    private var session: URLSession?
    private var dest: URL?
    private var onProgress: ((Int) -> Void)?
    private var onDone: ((Bool, URL?) -> Void)?
    private var finished = false
    private var lastPct = -1

    func start(url: URL, dest: URL, progress: @escaping (Int) -> Void, done: @escaping (Bool, URL?) -> Void) {
        self.dest = dest
        self.onProgress = progress
        self.onDone = done
        finished = false
        lastPct = -1
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 600
        let s = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
        session = s
        s.downloadTask(with: url).resume()
    }

    private func finish(_ ok: Bool, _ url: URL?) {
        if finished { return }
        finished = true
        onDone?(ok, url)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0, !finished else { return }
        let pct = Int(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) * 100.0)
        if pct != lastPct {
            lastPct = pct
            onProgress?(max(0, min(100, pct)))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode >= 400 {
            finish(false, nil)
            return
        }
        guard let dest = dest else {
            finish(false, nil)
            return
        }
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.moveItem(at: location, to: dest)
            let size = ((try? fm.attributesOfItem(atPath: dest.path))?[.size] as? NSNumber)?.int64Value ?? 0
            if size < 500000 {
                finish(false, nil)
                return
            }
            onProgress?(100)
            finish(true, dest)
        } catch {
            finish(false, nil)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error != nil { finish(false, nil) }
        session.finishTasksAndInvalidate()
    }
}