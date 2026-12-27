import Foundation

struct HotResult {
    var indexURL: URL?
    var versionName: String
    var updated: Bool = false
    /// 有新的完整安装包（IPA）需要更新
    var hasApkUpdate: Bool = false
    /// true = 强制更新（不能跳过）；false = 可选更新（可以暂不更新）
    var forceUpdate: Bool = false
    var forceURL: String = ""
    var forceVersion: String = ""
    var notes: String = ""
}

private enum HotError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let s): return s
        }
    }
}

/// 启动热更新：对接 03 文档。
/// 版本接口与安卓共用一份数据；安卓端发布的 hot zip 资源包 iOS 也可直接使用，
/// 因此以后只要发布热更新，安卓和 iOS 会一起更新。强制更新仅认 ios / general 平台。
final class HotUpdater {
    private static let api = "https://zhixi.dpdns.org/naiwa/api.php"
    private static let defaults = UserDefaults.standard

    static func bundledVersion() -> String {
        return (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    static func activeVersion() -> String {
        let bundled = bundledVersion()
        if defaults.string(forKey: "baseVersion") != bundled { return bundled }
        return defaults.string(forKey: "version") ?? bundled
    }

    static func run(progress: @escaping (String, Int) -> Void, done: @escaping (HotResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let res = perform(progress: progress, skipFull: false)
            DispatchQueue.main.async { done(res) }
        }
    }

    /// 用户在可选更新弹窗里点了「暂不更新」：跳过完整安装包检查，只做热更新并进入游戏
    static func runHotOnly(progress: @escaping (String, Int) -> Void, done: @escaping (HotResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let res = perform(progress: progress, skipFull: true)
            DispatchQueue.main.async { done(res) }
        }
    }

    /// 游戏内点「立即更新」：下载指定补丁并装到热更目录，成功后返回新入口地址
    static func applyPatch(url: String, version: String, completion: @escaping (URL?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let docs = (try? fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? fm.temporaryDirectory
            let hotRoot = docs.appendingPathComponent("hot", isDirectory: true)
            let hotTmp = docs.appendingPathComponent("hot_tmp", isDirectory: true)
            var newIndex: URL? = nil
            if !url.isEmpty, let blob = NetClient.shared.getData(url) {
                let cacheDir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
                let zipURL = cacheDir.appendingPathComponent("hot_patch.zip")
                try? fm.removeItem(at: zipURL)
                if (try? blob.write(to: zipURL)) != nil {
                    do {
                        try install(zip: zipURL, version: version, bundledVersion: bundledVersion(), hotRoot: hotRoot, tmp: hotTmp)
                        let idx = hotRoot.appendingPathComponent("www").appendingPathComponent("index.html")
                        if fm.fileExists(atPath: idx.path) { newIndex = idx }
                    } catch {
                        newIndex = nil
                    }
                }
                try? fm.removeItem(at: zipURL)
            }
            DispatchQueue.main.async { completion(newIndex) }
        }
    }

    private static func perform(progress: (String, Int) -> Void, skipFull: Bool) -> HotResult {
        let fm = FileManager.default
        let docs = (try? fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? fm.temporaryDirectory
        let hotRoot = docs.appendingPathComponent("hot", isDirectory: true)
        let hotTmp = docs.appendingPathComponent("hot_tmp", isDirectory: true)
        let bundleVer = bundledVersion()

        // App 升级后内置版本变化：旧热更目录作废，重新从内置资源开始
        if defaults.string(forKey: "baseVersion") != bundleVer {
            deleteRec(hotRoot)
            deleteRec(hotTmp)
            defaults.set(bundleVer, forKey: "baseVersion")
            defaults.removeObject(forKey: "version")
            defaults.removeObject(forKey: "ready")
        }

        var hotCorrupt = false
        if defaults.bool(forKey: "ready") {
            let hotWWW = hotRoot.appendingPathComponent("www")
            if !verifyHotDir(hotWWW) {
                // 图标 / 角色皮肤 / 语音 / 脚本缺文件：判定热更新目录损坏，清掉并重新下载
                hotCorrupt = true
                deleteRec(hotRoot)
                deleteRec(hotTmp)
                defaults.removeObject(forKey: "version")
                defaults.set(false, forKey: "ready")
            }
        }

        let currentVersion = defaults.string(forKey: "version") ?? bundleVer
        var res = HotResult(indexURL: nil, versionName: currentVersion)
        progress("正在检查文件…", 6)
        Thread.sleep(forTimeInterval: 0.35)

        var items: [[String: Any]] = []
        var fetched = false
        do {
            let url = api + "?action=versions&platform=ios&ver=" + currentVersion + "&caps=optfull"
            guard let body = NetClient.shared.getText(url) else { throw HotError.message("版本接口请求失败") }
            guard let data = body.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8) else { throw HotError.message("版本数据无效") }
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw HotError.message("版本接口返回的不是 JSON") }
            if !truthy(json["ok"]) { throw HotError.message("versions 接口返回失败") }
            items = (json["items"] as? [[String: Any]]) ?? []
            fetched = true
        } catch {
            fetched = false
        }

        // 1) 先看完整安装包：最低版本 = 线上最新「强制更新」完整包的版本，
        //    安装包内置版本低于它时，哪怕最新的是热更新，也必须先装最新的强制更新完整包
        if fetched && !skipFull, let pkg = pickFullPackage(items, bundledVersion: bundleVer) {
            res.hasApkUpdate = true
            res.forceUpdate = pkg.force
            res.forceURL = pkg.url
            res.forceVersion = pkg.version
            res.notes = pkg.notes
            res.versionName = currentVersion
            progress("发现新版本 v\(pkg.version)", 24)
            Thread.sleep(forTimeInterval: 0.2)
            return res
        }

        // 2) 热更新补丁：打开软件直接自动装好，不询问
        do {
            if !fetched { throw HotError.message("版本接口请求失败") }
            let best = pickLatestHot(items)
            let onlineVer = best.flatMap { ($0["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""

            if let item = best, hotCorrupt || compareVersion(onlineVer, currentVersion) > 0 {
                let dl = ((item["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let size = (item["size"] as? NSNumber)?.int64Value ?? 0

                if dl.isEmpty { throw HotError.message("更新条目缺少下载地址") }
                progress("正在检查配置… v\(onlineVer)", 14)
                guard let blob = NetClient.shared.getData(dl) else { throw HotError.message("下载更新包失败") }
                progress("正在检查配置…", 80)
                if size > 0 && Int64(blob.count) != size { throw HotError.message("更新包大小不一致") }

                let cacheDir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
                let zipURL = cacheDir.appendingPathComponent("hot_update.zip")
                try? fm.removeItem(at: zipURL)
                try blob.write(to: zipURL)

                progress("正在加载元素…", 86)
                try install(zip: zipURL, version: onlineVer, bundledVersion: bundleVer, hotRoot: hotRoot, tmp: hotTmp)
                try? fm.removeItem(at: zipURL)
                res.versionName = onlineVer
                res.updated = true
                progress("资源加载完成 v\(onlineVer)", 97)
                Thread.sleep(forTimeInterval: 0.25)
            } else {
                progress("正在加载元素…", 72)
                Thread.sleep(forTimeInterval: 0.2)
            }
        } catch {
            progress("正在加载本地资源…", 72)
            Thread.sleep(forTimeInterval: 0.2)
        }

        // 决定最终加载哪份资源
        let hotIndex = hotRoot.appendingPathComponent("www").appendingPathComponent("index.html")
        if defaults.bool(forKey: "ready"), fm.fileExists(atPath: hotIndex.path) {
            res.indexURL = hotIndex
            res.versionName = defaults.string(forKey: "version") ?? bundleVer
        } else {
            var bundledIndex = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "www")
            if bundledIndex == nil {
                bundledIndex = Bundle.main.resourceURL?.appendingPathComponent("www").appendingPathComponent("index.html")
            }
            if let u = bundledIndex, fm.fileExists(atPath: u.path) {
                res.indexURL = u
                res.versionName = bundleVer
            }
        }
        return res
    }

    /// 挑出平台允许（ios / general）、版本高于当前安装包内置版本的完整安装包（取最高一条）。
    /// 返回的 force = 是否必须安装：安装包版本低于「最低版本」（线上最新强制更新完整包的版本）就必须装。
    private static func pickFullPackage(_ items: [[String: Any]], bundledVersion: String) -> (version: String, url: String, notes: String, force: Bool)? {
        var best: [String: Any]? = nil
        var bestVer = ""
        var bestPrio = 0
        var minForce = ""
        for it in items {
            let plat = ((it["platform"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if plat != "ios" && plat != "general" { continue }
            let mode = ((it["mode"] as? String) ?? "hot").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let url = ((it["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let ver = ((it["version"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if url.isEmpty || ver.isEmpty { continue }
            let force = truthy(it["force"])
            let isFull = force || mode == "full"
            if !isFull { continue }
            if force && compareVersion(ver, minForce) > 0 { minForce = ver }
            if compareVersion(ver, bundledVersion) <= 0 { continue }
            let prio = plat == "ios" ? 3 : 2
            let cmp = compareVersion(ver, bestVer)
            if best == nil || cmp > 0 || (cmp == 0 && prio > bestPrio) {
                best = it
                bestVer = ver
                bestPrio = prio
            }
        }
        guard let b = best else { return nil }
        let bUrl = ((b["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let bNotes = ((b["notes"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let mandatory = !minForce.isEmpty && compareVersion(bundledVersion, minForce) < 0
        return (bestVer, bUrl, bNotes, mandatory)
    }

    /// 挑出最新热更新条目（跳过 force/full 强制更新条目）；热更新资源全平台通用：安卓端发布的 hot zip 也供 iOS 使用
    private static func pickLatestHot(_ items: [[String: Any]]) -> [String: Any]? {
        var best: [String: Any]? = nil
        var bestVer = ""
        var bestPrio = 0
        for it in items {
            let plat = ((it["platform"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let mode = ((it["mode"] as? String) ?? "hot").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let url = ((it["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let ver = ((it["version"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if url.isEmpty || ver.isEmpty { continue }
            let force = truthy(it["force"])
            let isFull = force || mode == "full"
            if isFull { continue }
            if plat != "ios" && plat != "general" && plat != "android" { continue }
            let prio = plat == "ios" ? 3 : (plat == "general" ? 2 : 1)
            let cmp = compareVersion(ver, bestVer)
            if best == nil || cmp > 0 || (cmp == 0 && prio > bestPrio) {
                best = it
                bestVer = ver
                bestPrio = prio
            }
        }
        return best
    }

    private static func install(zip: URL, version: String, bundledVersion: String, hotRoot: URL, tmp: URL) throws {
        let fm = FileManager.default
        deleteRec(tmp)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true, attributes: nil)
        var unzipErr: NSError?
        if !NWUnzip(zip.path, tmp.path, &unzipErr) {
            throw unzipErr ?? HotError.message("解压更新包失败")
        }

        // 兼容两种包结构：根目录直接是 manifest.json + index.html，或包了一层 www/
        var www = tmp
        var manifest = tmp.appendingPathComponent("manifest.json")
        if !fm.fileExists(atPath: manifest.path) {
            let nested = tmp.appendingPathComponent("www")
            let nestedManifest = nested.appendingPathComponent("manifest.json")
            if fm.fileExists(atPath: nestedManifest.path) {
                www = nested
                manifest = nestedManifest
            }
        }
        guard fm.fileExists(atPath: manifest.path) else { throw HotError.message("更新包缺少 manifest.json") }
        let mfData = try Data(contentsOf: manifest)
        guard let mf = (try? JSONSerialization.jsonObject(with: mfData)) as? [String: Any] else { throw HotError.message("manifest.json 格式不对") }
        let mfVer = ((mf["version"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if mfVer.isEmpty { throw HotError.message("manifest.json 缺少 version") }
        if mfVer != version { throw HotError.message("manifest 版本与发布版本不一致") }
        var entry = ((mf["entry"] as? String) ?? "index.html").trimmingCharacters(in: .whitespacesAndNewlines)
        if entry.isEmpty { entry = "index.html" }
        if !fm.fileExists(atPath: www.appendingPathComponent(entry).path) { throw HotError.message("更新包缺少入口文件") }
        if !fm.fileExists(atPath: www.appendingPathComponent("game.bundle.js").path) { throw HotError.message("更新包缺少 game.bundle.js") }
        try verifyManifestFiles(www, mf)

        let target = hotRoot.appendingPathComponent("www")
        let backup = hotRoot.appendingPathComponent("www_old")
        deleteRec(backup)
        if fm.fileExists(atPath: target.path) {
            try? fm.moveItem(at: target, to: backup)
        }
        try fm.createDirectory(at: hotRoot, withIntermediateDirectories: true, attributes: nil)
        do {
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.moveItem(at: www, to: target)
        } catch {
            deleteRec(target)
            if fm.fileExists(atPath: backup.path) { try? fm.moveItem(at: backup, to: target) }
            throw error
        }
        deleteRec(backup)
        deleteRec(tmp)
        defaults.set(version, forKey: "version")
        defaults.set(bundledVersion, forKey: "baseVersion")
        defaults.set(true, forKey: "ready")
    }

    /// 清掉热更新资源，让下次启动重新下载完整包（JS 检测缺文件时可调用）
    static func clearHot() {
        let fm = FileManager.default
        let docs = (try? fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? fm.temporaryDirectory
        deleteRec(docs.appendingPathComponent("hot", isDirectory: true))
        deleteRec(docs.appendingPathComponent("hot_tmp", isDirectory: true))
        defaults.removeObject(forKey: "version")
        defaults.set(false, forKey: "ready")
    }

    private static func verifyManifestFiles(_ www: URL, _ mf: [String: Any]) throws {
        let fm = FileManager.default
        guard let files = mf["files"] as? [String], !files.isEmpty else { throw HotError.message("manifest.json 缺少 files 清单") }
        let base = www.standardizedFileURL.path + "/"
        for rel in files {
            let f = www.appendingPathComponent(rel).standardizedFileURL
            guard f.path.hasPrefix(base) else { throw HotError.message("manifest 路径非法: \(rel)") }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: f.path, isDirectory: &isDir), !isDir.boolValue else {
                throw HotError.message("更新包缺少资源文件: \(rel)")
            }
            let size = ((try? fm.attributesOfItem(atPath: f.path))?[.size] as? NSNumber)?.int64Value ?? 0
            if size <= 0 { throw HotError.message("资源文件为空: \(rel)") }
        }
    }

    private static func verifyHotDir(_ www: URL) -> Bool {
        let fm = FileManager.default
        let manifest = www.appendingPathComponent("manifest.json")
        let index = www.appendingPathComponent("index.html")
        let bundle = www.appendingPathComponent("game.bundle.js")
        guard fm.fileExists(atPath: manifest.path), fm.fileExists(atPath: index.path), fm.fileExists(atPath: bundle.path) else { return false }
        guard let data = try? Data(contentsOf: manifest), let mf = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return (try? verifyManifestFiles(www, mf)) != nil
    }

    private static func deleteRec(_ url: URL) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) { return }
        try? fm.removeItem(at: url)
    }

    private static func truthy(_ v: Any?) -> Bool {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String { let l = s.lowercased(); return l == "1" || l == "true" || l == "yes" }
        return false
    }

    private static func compareVersion(_ a: String, _ b: String) -> Int {
        let pa = a.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        let pb = b.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        let n = max(pa.count, pb.count)
        for i in 0..<n {
            let x = i < pa.count ? numPart(String(pa[i])) : 0
            let y = i < pb.count ? numPart(String(pb[i])) : 0
            if x > y { return 1 }
            if x < y { return -1 }
        }
        return 0
    }

    private static func numPart(_ s: String) -> Int {
        var digits = ""
        for ch in s {
            if ch.isNumber { digits.append(ch) } else { break }
        }
        return Int(digits) ?? 0
    }
}
