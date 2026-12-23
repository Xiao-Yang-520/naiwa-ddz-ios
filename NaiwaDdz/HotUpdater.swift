import Foundation

struct HotResult {
    var indexURL: URL?
    var versionName: String
    var updated: Bool = false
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
            let res = perform(progress: progress)
            DispatchQueue.main.async { done(res) }
        }
    }

    private static func perform(progress: (String, Int) -> Void) -> HotResult {
        let fm = FileManager.default
        let docs = (try? fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? fm.temporaryDirectory
        let hotRoot = docs.appendingPathComponent("hot", isDirectory: true)
        let hotTmp = docs.appendingPathComponent("hot_tmp", isDirectory: true)
        let bundleVer = bundledVersion()

        if defaults.string(forKey: "baseVersion") != bundleVer {
            deleteRec(hotRoot)
            deleteRec(hotTmp)
            defaults.set(bundleVer, forKey: "baseVersion")
            defaults.removeObject(forKey: "version")
            defaults.removeObject(forKey: "ready")
        }

        let currentVersion = defaults.string(forKey: "version") ?? bundleVer
        var res = HotResult(indexURL: nil, versionName: currentVersion)
        progress("正在检查版本号…", 6)
        Thread.sleep(forTimeInterval: 0.35)

        do {
            let url = api + "?action=versions"
            guard let body = NetClient.shared.getText(url) else { throw HotError.message("版本接口请求失败") }
            guard let data = body.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8) else { throw HotError.message("版本数据无效") }
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw HotError.message("版本接口返回的不是 JSON") }
            if !truthy(json["ok"]) { throw HotError.message("versions 接口返回失败") }

            let items = (json["items"] as? [[String: Any]]) ?? []
            let best = pickLatest(items)
            let onlineVer = best.flatMap { ($0["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""

            if let item = best, compareVersion(onlineVer, currentVersion) > 0 {
                let mode = ((item["mode"] as? String) ?? "hot").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let force = truthy(item["force"])
                let dl = ((item["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let notes = ((item["notes"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let size = (item["size"] as? NSNumber)?.int64Value ?? 0

                if force || mode == "full" {
                    res.forceUpdate = true
                    res.forceURL = dl
                    res.forceVersion = onlineVer
                    res.notes = notes
                    res.versionName = onlineVer
                    progress("发现新版本 v\(onlineVer)，需要更新后才能继续", 60)
                    Thread.sleep(forTimeInterval: 0.2)
                    return res
                }

                if dl.isEmpty { throw HotError.message("更新条目缺少下载地址") }
                progress("发现新版本 v\(onlineVer)，正在获取最新资源…", 14)
                guard let blob = NetClient.shared.getData(dl) else { throw HotError.message("下载更新包失败") }
                progress("正在校验更新包…", 80)
                if size > 0 && Int64(blob.count) != size { throw HotError.message("更新包大小不一致") }

                let cacheDir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
                let zipURL = cacheDir.appendingPathComponent("hot_update.zip")
                try? fm.removeItem(at: zipURL)
                try blob.write(to: zipURL)

                progress("正在解压更新资源…", 86)
                try install(zip: zipURL, version: onlineVer, bundledVersion: bundleVer, hotRoot: hotRoot, tmp: hotTmp)
                try? fm.removeItem(at: zipURL)
                res.versionName = onlineVer
                res.updated = true
                progress("更新完成 v\(onlineVer)" + (notes.isEmpty ? "" : "：\(notes)"), 97)
                Thread.sleep(forTimeInterval: 0.25)
            } else {
                progress("当前已是最新版本", 72)
                Thread.sleep(forTimeInterval: 0.2)
            }
        } catch {
            progress("检查更新失败，使用本地资源", 72)
            Thread.sleep(forTimeInterval: 0.2)
        }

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

    private static func pickLatest(_ items: [[String: Any]]) -> [String: Any]? {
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
            if isFull {
                if plat != "ios" && plat != "general" { continue }
            } else {
                if plat != "ios" && plat != "general" && plat != "android" { continue }
            }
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