import Foundation
import CommonCrypto

/// 奶娃服务器网络工具：浏览器 UA + __test Cookie + slowAES 验证挑战。
/// 网页层 wx.request 与启动热更新都走这里。
final class NetClient {
    static let shared = NetClient()
    static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private let session: URLSession
    private let cookieKey = "naier_test_cookie"

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 90
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        session = URLSession(configuration: cfg)
    }

    private func cookieHeader() -> String? {
        if let c = UserDefaults.standard.string(forKey: cookieKey), !c.isEmpty { return c }
        return nil
    }

    private func saveCookie(_ c: String) {
        UserDefaults.standard.set(c, forKey: cookieKey)
    }

    private func hexData(_ hex: String) -> Data? {
        let chars = Array(hex)
        if chars.count % 2 != 0 { return nil }
        var data = Data(capacity: chars.count / 2)
        var i = 0
        while i < chars.count {
            let s = String(chars[i...i + 1])
            guard let b = UInt8(s, radix: 16) else { return nil }
            data.append(b)
            i += 2
        }
        return data
    }

    private func hexString(_ bytes: [UInt8]) -> String {
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// 返回 challenge HTML 文本；不是挑战页则返回 nil
    private func challengeText(_ data: Data) -> String? {
        guard data.count < 8000, let s = String(data: data, encoding: .utf8) else { return nil }
        if s.contains("slowAES") && s.contains("toNumbers(") { return s }
        return nil
    }

    private func solveChallenge(_ html: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "toNumbers\\(\"([0-9a-fA-F]{32})\"\\)", options: []) else { return nil }
        let ns = html as NSString
        let matches = re.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length))
        if matches.count < 3 { return nil }
        let a = ns.substring(with: matches[0].range(at: 1))
        let b = ns.substring(with: matches[1].range(at: 1))
        let c = ns.substring(with: matches[2].range(at: 1))
        guard let key = hexData(a), let iv = hexData(b), let ct = hexData(c) else { return nil }
        var out = [UInt8](repeating: 0, count: ct.count)
        let outCap = out.count
        let ctCount = ct.count
        var got = 0
        var status: CCCryptorStatus = CCCryptorStatus(kCCSuccess)
        ct.withUnsafeBytes { ctBuf in
            key.withUnsafeBytes { keyBuf in
                iv.withUnsafeBytes { ivBuf in
                    out.withUnsafeMutableBytes { outBuf in
                        status = CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(0),
                            keyBuf.baseAddress,
                            kCCKeySizeAES128,
                            ivBuf.baseAddress,
                            ctBuf.baseAddress,
                            ctCount,
                            outBuf.baseAddress,
                            outCap,
                            &got
                        )
                    }
                }
            }
        }
        if status != CCCryptorStatus(kCCSuccess) || got <= 0 { return nil }
        return "__test=" + hexString(Array(out.prefix(got)))
    }

    private func rawRequest(method: String, urlString: String, body: Data?, headers: [String: String]?, accept: String) -> (status: Int, data: Data, error: String?) {
        guard let url = URL(string: urlString) else { return (0, Data(), "地址无效") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 35
        req.setValue(Self.ua, forHTTPHeaderField: "User-Agent")
        req.setValue(accept, forHTTPHeaderField: "Accept")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        if let c = cookieHeader() { req.setValue(c, forHTTPHeaderField: "Cookie") }
        if let h = headers {
            for (k, v) in h {
                let lk = k.lowercased()
                if lk == "cookie" || lk == "user-agent" { continue }
                req.setValue(v, forHTTPHeaderField: k)
            }
        }
        let m = method.uppercased()
        if m != "GET" && m != "HEAD", let b = body, !b.isEmpty {
            req.httpBody = b
            if req.value(forHTTPHeaderField: "Content-Type") == nil {
                req.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            }
        }
        let sem = DispatchSemaphore(value: 0)
        var status = 0
        var data = Data()
        var err: String? = nil
        let task = session.dataTask(with: req) { d, resp, e in
            if let e = e {
                err = e.localizedDescription
            } else if let r = resp as? HTTPURLResponse {
                if let u = r.url, u.absoluteString != url.absoluteString {
                    // 重定向后的地址；状态码照常使用
                }
                status = r.statusCode
                data = d ?? Data()
            } else {
                err = "无响应"
            }
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 50)
        return (status, data, err)
    }

    /// JSON / 文本接口，自动处理 slowAES 验证挑战
    func request(method: String, url: String, body: String?, headersJson: String?) -> (status: Int, body: String, error: String?) {
        var hdrs: [String: String] = [:]
        if let hj = headersJson, let d = hj.data(using: .utf8), let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            for (k, v) in obj {
                if let s = v as? String { hdrs[k] = s } else { hdrs[k] = "\(v)" }
            }
        }
        var bodyData: Data? = nil
        if let b = body, !b.isEmpty { bodyData = b.data(using: .utf8) }
        let m = (method.isEmpty ? "GET" : method).uppercased()
        for _ in 0..<3 {
            let r = rawRequest(method: m, urlString: url, body: bodyData, headers: hdrs, accept: "application/json, text/plain, */*")
            if let e = r.error { return (r.status, "", e) }
            if let html = challengeText(r.data) {
                if let c = solveChallenge(html) { saveCookie(c); continue }
                return (r.status, "", "challenge failed")
            }
            let text = String(data: r.data, encoding: .utf8) ?? ""
            return (r.status, text, nil)
        }
        return (0, "", "challenge retry exhausted")
    }

    func getText(_ url: String) -> String? {
        for _ in 0..<3 {
            let r = rawRequest(method: "GET", urlString: url, body: nil, headers: nil, accept: "application/json, text/plain, */*")
            if r.error != nil || r.status >= 400 { return nil }
            if let html = challengeText(r.data) {
                if let c = solveChallenge(html) { saveCookie(c); continue }
                return nil
            }
            return String(data: r.data, encoding: .utf8)
        }
        return nil
    }

    func getData(_ url: String) -> Data? {
        for _ in 0..<3 {
            let r = rawRequest(method: "GET", urlString: url, body: nil, headers: nil, accept: "application/octet-stream, */*")
            if r.error != nil || r.status >= 400 { return nil }
            if let html = challengeText(r.data) {
                if let c = solveChallenge(html) { saveCookie(c); continue }
                return nil
            }
            return r.data
        }
        return nil
    }
}
