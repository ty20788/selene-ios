import Foundation
import UIKit
import WebKit
import AVFoundation
import Combine
import Network
import UniformTypeIdentifiers

/// 隐藏 WebView 的导航回调分发
final class NavHook: NSObject, WKNavigationDelegate {
    weak var model: AppModel?
    let kind: String
    init(kind: String, model: AppModel) {
        self.kind = kind
        self.model = model
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        model?.hiddenFinished(kind, webView)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if kind != "main" { model?.hiddenFinished(kind, webView) }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if kind != "main" { model?.hiddenFinished(kind, webView) }
    }
}

final class AppModel: NSObject, ObservableObject, WKScriptMessageHandler, UIDocumentPickerDelegate {

    @Published var verifyURL: URL?
    @Published var verifySrc = "hm"
    @Published var loginURL: URL?
    @Published var loginSrc = "hm"
    private(set) var webView: WKWebView!

    static let hanime = "https://hanime1.me"
    static let jm = "https://18comic.vip"
    static let iwaraSite = "https://www.iwara.tv"
    static let iwaraApi = "https://api.iwara.tv"
    static let asmrSite = "https://www.asmr.one"
    static let asmrApi = "https://api.asmr.one"
    static let updateDefault = "https://raw.githubusercontent.com/ty20788/selene-ios/main/update.json"
    static let iosUpdateDefault = "https://raw.githubusercontent.com/ty20788/selene-ios/main/ios-update.json"

    private struct Job {
        let path: String
        let mode: String
        let id: String
    }

    // hanime1
    private var hmWeb: WKWebView?
    private var hmQueue: [Job] = []
    private var hmBusy = false
    private var hmJob: Job?

    // 18comic
    private var jmWeb: WKWebView?
    private var jmQueue: [Job] = []
    private var jmBusy = false
    private var jmJob: Job?

    // iwara / asmr.one API
    private var apiWeb: WKWebView?
    private var apiQueue: [Job] = []
    private var apiBusy = false
    private var apiOrigin = ""
    private var apiReady = false

    private var hooks: [NavHook] = []
    private var mediaServer = LocalMediaServer()
    private var mediaPort = 0
    private var pendingLocalReq = ""
    private var appLoaded = false
    private var autoChecked = false

    override init() {
        super.init()

        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.websiteDataStore = .default()

        let kvJson = Self.kvJSON()
        let shim = Self.loadText("bridge_shim") ?? ""
        let script = WKUserScript(source: "window.__KV = \(kvJson);\nwindow.__MEDIA_PORT = 0;\nwindow.__COOKIE_INFO = {};\n" + shim,
                                  injectionTime: .atDocumentStart,
                                  forMainFrameOnly: true)
        cfg.userContentController.addUserScript(script)
        cfg.userContentController.add(self, name: "na")

        let w = WKWebView(frame: .zero, configuration: cfg)
        w.allowsBackForwardNavigationGestures = true
        w.allowsLinkPreview = false
        w.configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        if #available(iOS 16.4, *) {
            w.isInspectable = true
        }
        let mainHook = NavHook(kind: "main", model: self)
        hooks.append(mainHook)
        w.navigationDelegate = mainHook
        webView = w

        mediaServer.onReady = { [weak self] port in
            guard let self = self else { return }
            self.mediaPort = port
            if self.appLoaded {
                self.webView.evaluateJavaScript("window.__MEDIA_PORT = \(port);", completionHandler: nil)
            } else {
                let portScript = WKUserScript(source: "window.__MEDIA_PORT = \(port);\n",
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true)
                self.webView.configuration.userContentController.addUserScript(portScript)
                self.loadApp()
            }
        }
        mediaServer.start()
        // 万一本机媒体服务起不来，也别卡住启动
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            self?.loadApp()
        }
    }

    func loadApp() {
        if appLoaded { return }
        appLoaded = true
        if let u = Bundle.main.url(forResource: "app", withExtension: "html") {
            webView.loadFileURL(u, allowingReadAccessTo: u.deletingLastPathComponent())
        } else {
            webView.loadHTMLString("<h1>app.html missing</h1>", baseURL: nil)
        }
    }

    // ====================================================== 基础

    static func loadText(_ name: String) -> String? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "js") else { return nil }
        return try? String(contentsOf: u, encoding: .utf8)
    }

    static func jsStr(_ s: String) -> String {
        if let d = try? JSONSerialization.data(withJSONObject: [s], options: []),
           let t = String(data: d, encoding: .utf8), t.count >= 2 {
            return String(t.dropFirst().dropLast())
        }
        return "\"\""
    }

    static func kvDict() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: "selene_kv") as? [String: String]) ?? [:]
    }

    static func kvJSON() -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: kvDict(), options: []),
              let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }

    func desktopUA() -> String {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    }

    func makeHidden() -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.websiteDataStore = .default()
        let w = WKWebView(frame: .zero, configuration: cfg)
        // 用 WKWebView 自带 UA：自定义桌面 UA 会让 UA 与 Client Hints / 平台指纹对不上，
        // Cloudflare 会一直弹验证
        return w
    }

    func eval(_ js: String) {
        DispatchQueue.main.async {
            self.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func deliver(_ id: String, _ json: String) {
        DispatchQueue.main.async {
            let js = "window.__NA&&window.__NA.onData(\(Self.jsStr(id)),\(Self.jsStr(json)));"
            self.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func deliverIw(_ id: String, _ code: Int, _ body: String) {
        let o: [String: Any] = ["status": code, "body": body]
        let d = (try? JSONSerialization.data(withJSONObject: o)) ?? Data("{}".utf8)
        deliver(id, String(data: d, encoding: .utf8) ?? "{}")
    }

    func hiddenFinished(_ kind: String, _ web: WKWebView) {
        if kind == "main" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.refreshCookieInfo()
                if let self = self, !self.autoChecked {
                    self.autoChecked = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        self.checkUpdate(silent: true)
                    }
                }
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self = self else { return }
            switch kind {
            case "hm": self.runHmExtract(web, retry: 0)
            case "jm": self.runJmExtract(web, retry: 0)
            case "api":
                self.apiReady = true
                self.pumpApi()
            default: break
            }
        }
    }

    // ====================================================== hanime1

    func hmLoad(path: String, mode: String, id: String) {
        let p = path.hasPrefix("/") ? path : "/" + path
        hmQueue.append(Job(path: p, mode: mode, id: id))
        pumpHm()
    }

    func pumpHm() {
        if hmBusy || hmQueue.isEmpty { return }
        if hmWeb == nil {
            let w = makeHidden()
            let h = NavHook(kind: "hm", model: self)
            hooks.append(h)
            w.navigationDelegate = h
            hmWeb = w
        }
        let job = hmQueue.removeFirst()
        hmJob = job
        hmBusy = true
        guard let url = URL(string: Self.hanime + job.path) else {
            hmBusy = false
            deliver(job.id, "{\"error\":\"bad url\"}")
            pumpHm()
            return
        }
        hmWeb?.load(URLRequest(url: url))
    }

    func runHmExtract(_ web: WKWebView, retry: Int) {
        guard hmBusy, let job = hmJob else { return }
        let js = Self.loadText(job.mode == "watch" ? "extract_watch" : "extract_list") ?? ""
        web.evaluateJavaScript(js) { [weak self] res, _ in
            guard let self = self, self.hmBusy, let cur = self.hmJob, cur.id == job.id else { return }
            let json = (res as? String) ?? "{\"error\":\"empty\"}"
            if json.contains("\"challenge\":true") && retry < 12 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    self.runHmExtract(web, retry: retry + 1)
                }
                return
            }
            self.hmBusy = false
            self.hmJob = nil
            self.deliver(job.id, json)
            self.pumpHm()
        }
    }

    // ====================================================== 18comic

    func jmLoad(path: String, mode: String, id: String) {
        let p = path.hasPrefix("/") ? path : "/" + path
        jmQueue.append(Job(path: p, mode: mode, id: id))
        pumpJm()
    }

    func pumpJm() {
        if jmBusy || jmQueue.isEmpty { return }
        if jmWeb == nil {
            let w = makeHidden()
            let h = NavHook(kind: "jm", model: self)
            hooks.append(h)
            w.navigationDelegate = h
            jmWeb = w
        }
        let job = jmQueue.removeFirst()
        jmJob = job
        jmBusy = true
        guard let url = URL(string: Self.jm + job.path) else {
            jmBusy = false
            deliver(job.id, "{\"error\":\"bad url\"}")
            pumpJm()
            return
        }
        jmWeb?.load(URLRequest(url: url))
    }

    func runJmExtract(_ web: WKWebView, retry: Int) {
        guard jmBusy, let job = jmJob else { return }
        let name: String
        if job.mode == "album" { name = "extract_jm_album" }
        else if job.mode == "photo" { name = "extract_jm_photo" }
        else { name = "extract_jm_list" }
        let js = Self.loadText(name) ?? ""
        web.evaluateJavaScript(js) { [weak self] res, _ in
            guard let self = self, self.jmBusy, let cur = self.jmJob, cur.id == job.id else { return }
            let json = (res as? String) ?? "{\"error\":\"empty\"}"
            if json.contains("\"challenge\":true") && retry < 12 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    self.runJmExtract(web, retry: retry + 1)
                }
                return
            }
            self.jmBusy = false
            self.jmJob = nil
            self.deliver(job.id, json)
            self.pumpJm()
        }
    }

    // ====================================================== iwara / asmr.one API

    func apiLoad(src: String, path: String, id: String) {
        var p = path
        if p.hasPrefix("//") { p = "https:" + p }
        if p.hasPrefix("/") {
            p = (src == "am" ? Self.asmrApi : Self.iwaraApi) + p
        }
        apiQueue.append(Job(path: p, mode: src, id: id))
        pumpApi()
    }

    func pumpApi() {
        guard !apiBusy else { return }
        guard let job = apiQueue.first else { return }
        if apiWeb == nil {
            let w = makeHidden()
            let h = NavHook(kind: "api", model: self)
            hooks.append(h)
            w.navigationDelegate = h
            apiWeb = w
        }
        let origin = job.mode == "am" ? Self.asmrSite : Self.iwaraSite
        if apiOrigin != origin || !apiReady {
            apiOrigin = origin
            apiReady = false
            apiWeb?.loadHTMLString("<!doctype html><html><head><meta charset='utf-8'></head><body></body></html>",
                                   baseURL: URL(string: origin + "/"))
            return
        }
        apiQueue.removeFirst()
        apiBusy = true
        runFetch(job)
    }

    private func runFetch(_ job: Job) {
        let js = """
        const r = await fetch(url, {credentials:'include', headers:{'Accept':'application/json'}});
        const t = await r.text();
        return [r.status, t];
        """
        let handler: (Result<Any, Error>) -> Void = { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let v):
                let arr = v as? [Any] ?? []
                let code = (arr.first as? NSNumber)?.intValue ?? -1
                let body = (arr.count > 1 ? (arr[1] as? String ?? "") : "")
                self.deliverIw(job.id, code, body)
            case .failure:
                self.deliverIw(job.id, -1, "{\"error\":\"fetch failed\"}")
            }
            self.apiBusy = false
            self.pumpApi()
        }
        if #available(iOS 14.0, *) {
            apiWeb?.callAsyncJavaScript(js, arguments: ["url": job.path], in: nil, in: .page, completionHandler: handler)
        } else {
            deliverIw(job.id, -1, "{\"error\":\"iOS 14+ required\"}")
            apiBusy = false
            pumpApi()
        }
    }

    // ====================================================== 辅助站 HTTP / 云同步

    static func auxHostOk(_ host: String) -> Bool {
        let h = host.lowercased()
        let ok = ["hentaiasmr.moe", "asmrhentai.net", "asmr18.fans", "jasmr.net", "japaneseasmr.com",
                  "asmrmoon.com", "cloudintech.net", "weeab0o.xyz", "weeabo0.xyz", "dlsite.jp"]
        for s in ok {
            if h == s || h.hasSuffix("." + s) { return true }
        }
        return false
    }

    func auxHttp(_ method: String, _ url: String, _ headersJson: String, _ bodyB64: String, _ reqId: String) {
        guard let u = URL(string: url), let host = u.host, Self.auxHostOk(host) else {
            deliverAux(reqId, "{\"status\":-1,\"error\":\"host blocked\"}")
            return
        }
        var req = URLRequest(url: u)
        req.httpMethod = method.isEmpty ? "GET" : method
        req.timeoutInterval = 25
        if let d = headersJson.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: String] {
            for (k, v) in obj { req.setValue(v, forHTTPHeaderField: k) }
        }
        if !bodyB64.isEmpty, let raw = Data(base64Encoded: bodyB64) {
            req.httpBody = raw
        }
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            var out: [String: Any] = [:]
            if let http = resp as? HTTPURLResponse {
                out["status"] = http.statusCode
                out["ctype"] = http.mimeType ?? ""
                out["b64"] = (data ?? Data()).base64EncodedString()
            } else {
                out["status"] = -1
                out["error"] = err?.localizedDescription ?? "network"
            }
            let json = (try? JSONSerialization.data(withJSONObject: out))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{\"status\":-1}"
            self?.deliverAux(reqId, json)
        }.resume()
    }

    func deliverAux(_ reqId: String, _ json: String) {
        DispatchQueue.main.async {
            let js = "window.__NA&&window.__NA.onAux&&window.__NA.onAux(\(Self.jsStr(reqId)),\(Self.jsStr(json)));"
            self.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func syncHttp(_ method: String, _ url: String, _ token: String, _ body: String, _ reqId: String) {
        guard let u = URL(string: url) else {
            deliverSync(reqId, status: -1, body: "bad url")
            return
        }
        var req = URLRequest(url: u)
        req.httpMethod = method.isEmpty ? "GET" : method
        req.timeoutInterval = 25
        if !token.isEmpty { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("selene-ios", forHTTPHeaderField: "User-Agent")
        if !body.isEmpty {
            req.httpBody = body.data(using: .utf8)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            let st = (resp as? HTTPURLResponse)?.statusCode ?? -1
            let bodyStr = data.flatMap { String(data: $0, encoding: .utf8) } ?? (err?.localizedDescription ?? "")
            self?.deliverSync(reqId, status: st, body: bodyStr)
        }.resume()
    }

    func deliverSync(_ reqId: String, status: Int, body: String) {
        let o: [String: Any] = ["status": status, "body": body]
        let d = (try? JSONSerialization.data(withJSONObject: o)) ?? Data("{}".utf8)
        let json = String(data: d, encoding: .utf8) ?? "{}"
        DispatchQueue.main.async {
            let js = "window.__NA&&window.__NA.onSync&&window.__NA.onSync(\(Self.jsStr(reqId)),\(Self.jsStr(json)));"
            self.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    // ====================================================== 站点登录 / cookie

    func startSiteLogin(_ src: String) {
        loginSrc = src
        let map = ["iw": "https://www.iwara.tv/", "hm": "https://hanime1.me/",
                   "jm": "https://18comic.vip/", "am": "https://www.asmr.one/"]
        loginURL = URL(string: map[src] ?? Self.hanime)
    }

    func finishSiteLogin() {
        let src = loginSrc
        loginURL = nil
        refreshCookieInfo { [weak self] in
            self?.eval("window.__NA&&window.__NA.onSiteLogin&&window.__NA.onSiteLogin(\(Self.jsStr(src)),true);")
        }
    }

    func refreshCookieInfo(_ completion: (() -> Void)? = nil) {
        guard let web = webView else { completion?(); return }
        web.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            var info: [String: String] = [:]
            let sites: [(String, String)] = [("iw", "iwara.tv"), ("hm", "hanime1.me"), ("jm", "18comic"), ("am", "asmr.one")]
            for (key, domain) in sites {
                let arr = cookies.filter { ($0.domain.lowercased()).contains(domain) }
                let token = arr.contains { c in
                    let n = c.name.lowercased()
                    return n.contains("token") || n.contains("session") || n.contains("auth")
                }
                let o: [String: Any] = ["count": arr.count, "token": token]
                if let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) {
                    info[key] = s
                }
            }
            let infoJson = (try? JSONSerialization.data(withJSONObject: info))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            DispatchQueue.main.async {
                self?.eval("window.__COOKIE_INFO = \(infoJson);")
                completion?()
            }
        }
    }

    // ====================================================== 本机文件夹（本地库）

    func pickLocalFolder(_ reqId: String) {
        pendingLocalReq = reqId
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.folder], asCopy: false)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        DispatchQueue.main.async {
            if let top = Self.topVC() {
                top.present(picker, animated: true)
            } else {
                self.deliverLocalFolder(reqId, "{\"ok\":false,\"error\":\"打不开文件夹选择器\"}")
            }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let req = pendingLocalReq
        pendingLocalReq = ""
        guard let url = urls.first else {
            deliverLocalFolder(req, "{\"ok\":false,\"cancelled\":true}")
            return
        }
        let folderID = UUID().uuidString
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let bm = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
                LocalMediaServer.saveFolder(id: folderID, bookmark: bm)
                let files = self?.scanLocalFolder(url, folderID: folderID) ?? []
                let root = "ioslocal://" + folderID + "/"
                let obj: [String: Any] = ["ok": true, "name": url.lastPathComponent, "uri": root, "files": files]
                let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
                let json = String(data: data, encoding: .utf8) ?? "{}"
                DispatchQueue.main.async { self?.deliverLocalFolder(req, json) }
            } catch {
                let msg = "{\"ok\":false,\"error\":\(Self.jsStr(error.localizedDescription))}"
                DispatchQueue.main.async { self?.deliverLocalFolder(req, msg) }
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let req = pendingLocalReq
        pendingLocalReq = ""
        deliverLocalFolder(req, "{\"ok\":false,\"cancelled\":true}")
    }

    private func scanLocalFolder(_ root: URL, folderID: String) -> [[String: Any]] {
        let audioExts: Set<String> = ["mp3", "m4a", "wav", "flac", "ogg", "opus", "aac"]
        let subExts: Set<String> = ["srt", "vtt", "lrc", "ass", "ssa", "smi", "sami", "sub", "txt", "json", "ttml", "xml", "sbv", "stl", "dfxp"]
        var files: [[String: Any]] = []
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey]
        let rootPath = root.standardizedFileURL.path
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return files }
        var count = 0
        while let f = en.nextObject() as? URL {
            if count >= 5000 { break }
            let vals = try? f.resourceValues(forKeys: keys)
            if vals?.isDirectory == true { continue }
            let ext = f.pathExtension.lowercased()
            let kind: String
            if audioExts.contains(ext) { kind = "audio" }
            else if subExts.contains(ext) { kind = "sub" }
            else { continue }
            count += 1
            var rel = f.standardizedFileURL.path
            if rel.hasPrefix(rootPath) { rel = String(rel.dropFirst(rootPath.count)) }
            rel = rel.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if rel.isEmpty { rel = f.lastPathComponent }
            let uri = "ioslocal://" + folderID + "/" + LocalMediaServer.b64urlEncode(rel)
            var size = vals?.fileSize ?? 0
            if size < 0 { size = 0 }
            var dur = 0
            if kind == "audio" {
                let asset = AVURLAsset(url: f)
                let secs = CMTimeGetSeconds(asset.duration)
                if secs.isFinite && secs > 0 { dur = Int(secs * 1000) }
            }
            files.append(["uri": uri, "name": f.lastPathComponent, "rel": rel, "kind": kind, "size": size, "dur": dur])
        }
        return files
    }

    func deliverLocalFolder(_ reqId: String, _ json: String) {
        DispatchQueue.main.async {
            let js = "window.__NA&&window.__NA.onLocalFolder&&window.__NA.onLocalFolder(\(Self.jsStr(reqId)),\(Self.jsStr(json)));"
            self.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    // ====================================================== JS 桥

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "na",
              let body = message.body as? [String: Any],
              let m = body["m"] as? String else { return }
        let args = body["args"] as? [Any] ?? []
        DispatchQueue.main.async { self.handle(m, args) }
    }

    private func sa(_ args: [Any], _ i: Int) -> String {
        i < args.count ? (args[i] as? String ?? "") : ""
    }

    private func ia(_ args: [Any], _ i: Int) -> Int {
        i < args.count ? ((args[i] as? NSNumber)?.intValue ?? 0) : 0
    }

    private func handle(_ m: String, _ args: [Any]) {
        switch m {
        case "kvSet":
            var kv = Self.kvDict()
            kv[sa(args, 0)] = sa(args, 1)
            UserDefaults.standard.set(kv, forKey: "selene_kv")
        case "hmLoad":
            hmLoad(path: sa(args, 0), mode: sa(args, 1), id: sa(args, 2))
        case "jmLoad":
            jmLoad(path: sa(args, 0), mode: sa(args, 1), id: sa(args, 2))
        case "iwLoad":
            apiLoad(src: "iw", path: sa(args, 0), id: sa(args, 1))
        case "amLoad":
            apiLoad(src: "am", path: sa(args, 0), id: sa(args, 1))
        case "iwDone":
            deliverIw(sa(args, 0), ia(args, 1), sa(args, 2))
        case "auxHttp":
            auxHttp(sa(args, 0), sa(args, 1), sa(args, 2), sa(args, 3), sa(args, 4))
        case "pickLocalFolder":
            pickLocalFolder(sa(args, 0))
        case "siteLogin":
            startSiteLogin(sa(args, 0))
        case "syncHttp":
            syncHttp(sa(args, 0), sa(args, 1), sa(args, 2), sa(args, 3), sa(args, 4))
        case "download":
            saveDownload(url: sa(args, 0), name: sa(args, 1))
        case "downloadApk":
            handleUpdateAction(url: sa(args, 0), name: sa(args, 1))
        case "checkUpdate":
            checkUpdate()
        case "keepAlive":
            let on = (args.first as? Bool) ?? ((args.first as? NSNumber)?.boolValue ?? false)
            setAudioSession(on)
        case "openExternal":
            if let u = URL(string: sa(args, 0)) { UIApplication.shared.open(u) }
        case "verify":
            let vsrc = sa(args, 0)
            verifySrc = (vsrc == "jm") ? "jm" : "hm"
            verifyURL = URL(string: (verifySrc == "jm" ? Self.jm : Self.hanime) + "/")
        case "share":
            shareText(sa(args, 0))
        case "toast":
            toast(sa(args, 0))
        case "exitApp":
            break
        default:
            break
        }
    }

    func finishVerify() {
        verifyURL = nil
        let js = "window.__NA&&window.__NA.onVerify&&window.__NA.onVerify('\(verifySrc)');"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    // ====================================================== 下载 / 更新 / 后台音频

    func handleUpdateAction(url: String, name: String) {
        guard let u = URL(string: url) else { return }
        let scheme = (u.scheme ?? "").lowercased()
        let host = (u.host ?? "").lowercased()
        if scheme == "itms-services" || scheme == "itms-apps" || host.contains("apps.apple.com") || host.contains("testflight.apple.com") {
            UIApplication.shared.open(u)
            return
        }
        // .ipa：下载后走分享面板（AltStore / 文件 / 隔空投送）；Android 的 .apk 在这里统一改后缀
        var safe = name
        if u.pathExtension.lowercased() == "ipa" {
            safe = "selene-" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "update") + ".ipa"
        }
        saveDownload(url: url, name: safe, asUpdate: true)
    }

    func saveDownload(url: String, name: String, asUpdate: Bool = false) {
        guard let u = URL(string: url) else { return }
        let task = URLSession.shared.downloadTask(with: u) { [weak self] tmp, _, _ in
            guard let tmp = tmp else {
                DispatchQueue.main.async { self?.toast("下载失败") }
                return
            }
            var safe = name.isEmpty ? (u.lastPathComponent.isEmpty ? "selene-file" : u.lastPathComponent) : name
            safe = safe.replacingOccurrences(of: "/", with: "_")
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Downloads", isDirectory: true)
            try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
            let dst = docs.appendingPathComponent(safe)
            try? FileManager.default.removeItem(at: dst)
            try? FileManager.default.moveItem(at: tmp, to: dst)
            DispatchQueue.main.async {
                self?.toast("已下载：" + safe)
                if asUpdate {
                    self?.shareItems([dst])
                } else {
                    self?.shareText("已下载：\n" + dst.path)
                }
            }
        }
        task.resume()
    }

    func checkUpdate(silent: Bool = false) {
        let urlStr = Self.kvDict()["updateUrlIos"] ?? Self.iosUpdateDefault
        guard let u = URL(string: urlStr) else { return }
        URLSession.shared.dataTask(with: u) { [weak self] data, _, err in
            var res: [String: Any] = [
                "status": -1,
                "currentCode": Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0,
                "currentName": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.16"
            ]
            if let data = data,
               let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                var m = raw
                if let ios = raw["ios"] as? [String: Any] {
                    m = ios.merging(raw.filter { $0.key != "ios" }) { a, _ in a }
                }
                var action = ""
                if let store = m["appStoreUrl"] as? String, !store.isEmpty {
                    action = store
                } else if let tf = m["testflightUrl"] as? String, !tf.isEmpty {
                    action = tf
                } else if let ota = m["otaManifestUrl"] as? String, !ota.isEmpty {
                    let enc = ota.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ota
                    action = "itms-services://?action=download-manifest&url=" + enc
                } else if let ipa = m["ipaUrl"] as? String, !ipa.isEmpty {
                    action = ipa
                } else if let url = m["url"] as? String {
                    action = url
                }
                if !action.isEmpty { m["url"] = action }
                res["status"] = 200
                res["manifest"] = m
            } else {
                res["error"] = err?.localizedDescription ?? "network"
            }
            if silent, let m = res["manifest"] as? [String: Any] {
                var nc = 0
                if let n = m["versionCode"] as? NSNumber { nc = n.intValue }
                else if let s = m["versionCode"] as? String { nc = Int(s) ?? 0 }
                if nc <= 0 || nc <= (res["currentCode"] as? Int ?? 0) { return }
            }
            let d = (try? JSONSerialization.data(withJSONObject: res)) ?? Data("{}".utf8)
            let s = String(data: d, encoding: .utf8) ?? "{}"
            DispatchQueue.main.async {
                let js = "window.__NA&&window.__NA.onUpdate&&window.__NA.onUpdate(\(Self.jsStr(s)));"
                self?.webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }.resume()
    }

    func setAudioSession(_ on: Bool) {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [])
        try? s.setActive(on)
    }

    func toast(_ msg: String) {
        let js = "(function(){var t=document.getElementById('toast');if(t){t.textContent=\(Self.jsStr(msg));t.className='toast show';setTimeout(function(){t.className='toast';},1900);}})();"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func shareText(_ text: String) {
        guard let top = Self.topVC(), !text.isEmpty else { return }
        let a = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        top.present(a, animated: true)
    }

    func shareItems(_ items: [Any]) {
        guard let top = Self.topVC(), !items.isEmpty else { return }
        let a = UIActivityViewController(activityItems: items, applicationActivities: nil)
        top.present(a, animated: true)
    }

    static func topVC() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let win = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
        var vc = win?.rootViewController
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
}

// ============================================================ 本机媒体代理（127.0.0.1）
// HTML 里的 <audio> 不能自定义 Referer，也不能读 App 沙盒外的本地文件；
// 这个极简 HTTP 服务把 /m?u=、/stream.m3u8?u=、/local?u= 转到带 Referer 的远程请求或本地文件，支持 Range。
final class LocalMediaServer: NSObject {

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "selene.localmedia")
    private var session: URLSession!
    private(set) var port: Int = 0
    var onReady: ((Int) -> Void)?

    private static let proxyHosts = ["hentaiasmr.moe", "asmrhentai.net", "weeab0o.xyz", "weeabo0.xyz"]
    private static let auxUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: cfg)
    }

    func start() {
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.stateUpdateHandler = { [weak self, weak l] state in
                if case .ready = state {
                    let p = Int(l?.port?.rawValue ?? 0)
                    if p > 0 {
                        self?.port = p
                        self?.onReady?(p)
                    }
                }
            }
            listener = l
            l.start(queue: queue)
        } catch {
            // 起不来就保持 port=0；页面会退回原始 URL
        }
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, Data())
    }

    private func receive(_ conn: NWConnection, _ buf: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, complete, _ in
            guard let self = self else { conn.cancel(); return }
            var b = buf
            if let d = data { b.append(d) }
            if let r = b.range(of: Data("\r\n\r\n".utf8)) {
                let head = b.subdata(in: 0..<r.lowerBound)
                self.handleRequest(conn, head: head)
                return
            }
            if complete || b.count > 262144 { conn.cancel(); return }
            self.receive(conn, b)
        }
    }

    private func handleRequest(_ conn: NWConnection, head: Data) {
        guard let text = String(data: head, encoding: .utf8) else { conn.cancel(); return }
        let lines = text.components(separatedBy: "\r\n")
        guard let first = lines.first else { conn.cancel(); return }
        let parts = first.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2 else { conn.cancel(); return }
        let method = parts[0].uppercased()
        let target = parts[1]
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            if let i = l.firstIndex(of: ":") {
                headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let range = headers["range"]
        guard let comps = URLComponents(string: "http://127.0.0.1" + target),
              let q = comps.queryItems?.first(where: { $0.name == "u" })?.value else {
            respond(conn, 400, method, ["Content-Type": "text/plain"], Data("bad request".utf8))
            return
        }
        if comps.path == "/local" {
            serveLocal(conn, method: method, token: q, range: range)
        } else if comps.path == "/m" || comps.path == "/stream.m3u8" {
            proxy(conn, method: method, raw: q, playlist: comps.path == "/stream.m3u8", range: range)
        } else {
            respond(conn, 404, method, ["Content-Type": "text/plain"], Data("not found".utf8))
        }
    }

    // MARK: - 远程媒体代理

    private func proxy(_ conn: NWConnection, method: String, raw: String, playlist: Bool, range: String?) {
        guard let u = URL(string: raw), let host = u.host else {
            respond(conn, 400, method, ["Content-Type": "text/plain"], Data("bad url".utf8))
            return
        }
        guard let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http",
              LocalMediaServer.proxyHostOk(host) else {
            respond(conn, 403, method, ["Content-Type": "text/plain"], Data("blocked".utf8))
            return
        }
        var req = URLRequest(url: u)
        req.timeoutInterval = 30
        req.setValue(LocalMediaServer.auxUA, forHTTPHeaderField: "User-Agent")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        if let ref = LocalMediaServer.auxReferer(host) { req.setValue(ref, forHTTPHeaderField: "Referer") }
        if host.lowercased().hasSuffix("asmrhentai.net") { req.setValue("https://asmrhentai.net", forHTTPHeaderField: "Origin") }
        let targetIsList = u.path.lowercased().hasSuffix(".m3u8")
        if let r = range, !targetIsList { req.setValue(r, forHTTPHeaderField: "Range") }
        session.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            let http = resp as? HTTPURLResponse
            let code = http?.statusCode ?? 502
            let ctype = http?.mimeType ?? "application/octet-stream"
            let isList = playlist || targetIsList || ctype.lowercased().contains("mpegurl")
            if isList && code >= 200 && code < 300 && method != "HEAD" {
                let txt = String(data: data ?? Data(), encoding: .utf8) ?? ""
                let base = http?.url?.absoluteString ?? u.absoluteString
                let body = self.rewriteM3u8(txt, base: base)
                self.queue.async {
                    self.respond(conn, 200, method,
                                 ["Content-Type": "application/vnd.apple.mpegurl", "Cache-Control": "no-store"],
                                 Data(body.utf8))
                }
                return
            }
            if code < 200 || code >= 300 {
                let msg = err?.localizedDescription ?? "upstream \(code)"
                self.queue.async {
                    self.respond(conn, code, method, ["Content-Type": "text/plain"], Data(msg.utf8))
                }
                return
            }
            var outHeaders: [String: String] = ["Content-Type": ctype, "Accept-Ranges": "bytes"]
            if let cr = http?.value(forHTTPHeaderField: "Content-Range") { outHeaders["Content-Range"] = cr }
            let body = data ?? Data()
            self.queue.async {
                self.respond(conn, code, method, outHeaders, body)
            }
        }.resume()
    }

    private func rewriteM3u8(_ text: String, base: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var out: [String] = []
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { out.append(line); continue }
            if t.hasPrefix("#") {
                out.append(replaceURIAttribute(line, base: base))
            } else {
                let abs = resolveURL(base, t)
                out.append(proxyTarget(abs, playlist: abs.lowercased().contains(".m3u8")))
            }
        }
        return out.joined(separator: "\n")
    }

    private func replaceURIAttribute(_ line: String, base: String) -> String {
        var result = line
        var search = result.startIndex
        while let r = result.range(of: "URI=\"", range: search..<result.endIndex) {
            guard let end = result[r.upperBound...].firstIndex(of: "\"") else { break }
            let uri = String(result[r.upperBound..<end])
            if !uri.hasPrefix("data:") {
                let abs = resolveURL(base, uri)
                let repl = proxyTarget(abs, playlist: abs.lowercased().contains(".m3u8"))
                result.replaceSubrange(r.upperBound..<end, with: repl)
                search = result.index(r.upperBound, offsetBy: repl.count)
            } else {
                search = end
            }
        }
        return result
    }

    private func resolveURL(_ base: String, _ ref: String) -> String {
        if let b = URL(string: base), let u = URL(string: ref, relativeTo: b) { return u.absoluteString }
        return ref
    }

    private func proxyTarget(_ target: String, playlist: Bool) -> String {
        guard let u = URL(string: target), let host = u.host, LocalMediaServer.proxyHostOk(host) else { return target }
        var comps = URLComponents()
        comps.scheme = "http"
        comps.host = "127.0.0.1"
        comps.port = port
        comps.path = (playlist || u.path.lowercased().hasSuffix(".m3u8")) ? "/stream.m3u8" : "/m"
        comps.queryItems = [URLQueryItem(name: "u", value: target)]
        return comps.string ?? target
    }

    // MARK: - 本地文件

    private func serveLocal(_ conn: NWConnection, method: String, token: String, range: String?) {
        guard let (folderURL, rel) = LocalMediaServer.resolveLocalToken(token) else {
            respond(conn, 404, method, ["Content-Type": "text/plain"], Data("not found".utf8))
            return
        }
        let scoped = folderURL.startAccessingSecurityScopedResource()
        defer { if scoped { folderURL.stopAccessingSecurityScopedResource() } }
        let fileURL = folderURL.appendingPathComponent(rel)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let sizeNum = attrs[.size] as? NSNumber else {
            respond(conn, 404, method, ["Content-Type": "text/plain"], Data("not found".utf8))
            return
        }
        let size = sizeNum.int64Value
        let ext = fileURL.pathExtension.lowercased()
        var start: Int64 = 0, end: Int64 = size - 1
        var partial = false
        if let r = range, let parsed = parseRange(r, size: size) {
            start = parsed.0; end = parsed.1; partial = true
        }
        if end < start || size <= 0 {
            respond(conn, 416, method, ["Content-Range": "bytes */\(max(0, size))"], Data())
            return
        }
        let length = end - start + 1
        var headers: [String: String] = [
            "Content-Type": LocalMediaServer.mimeOf(ext),
            "Content-Length": "\(length)",
            "Accept-Ranges": "bytes"
        ]
        if partial { headers["Content-Range"] = "bytes \(start)-\(end)/\(size)" }
        guard let fh = try? FileHandle(forReadingFrom: fileURL) else {
            respond(conn, 500, method, ["Content-Type": "text/plain"], Data("open failed".utf8))
            return
        }
        try? fh.seek(toOffset: UInt64(start))
        var headerText = "HTTP/1.1 \(partial ? 206 : 200) \(partial ? "Partial Content" : "OK")\r\n"
        headers["Connection"] = "close"
        headers["Access-Control-Allow-Origin"] = "*"
        for (k, v) in headers { headerText += "\(k): \(v)\r\n" }
        headerText += "\r\n"
        let headData = Data(headerText.utf8)
        if method == "HEAD" {
            conn.send(content: headData, completion: .contentProcessed { _ in conn.cancel() })
            try? fh.close()
            return
        }
        conn.send(content: headData, completion: .contentProcessed { [weak self] _ in
            self?.sendFileBody(conn, fh, remaining: length)
        })
    }

    private func sendFileBody(_ conn: NWConnection, _ fh: FileHandle, remaining: Int64) {
        if remaining <= 0 {
            try? fh.close()
            conn.cancel()
            return
        }
        let chunkLen = Int(min(remaining, 65536))
        let chunk = fh.readData(ofLength: chunkLen)
        if chunk.isEmpty {
            try? fh.close()
            conn.cancel()
            return
        }
        conn.send(content: chunk, completion: .contentProcessed { [weak self] _ in
            self?.sendFileBody(conn, fh, remaining: remaining - Int64(chunk.count))
        })
    }

    private func parseRange(_ header: String, size: Int64) -> (Int64, Int64)? {
        guard let r = header.range(of: "bytes=") else { return nil }
        var spec = String(header[r.upperBound...])
        if let c = spec.firstIndex(of: ",") { spec = String(spec[..<c]) }
        let parts = spec.trimmingCharacters(in: .whitespaces).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        if parts[0].isEmpty {
            guard let suffix = Int64(parts[1]) else { return nil }
            let s = max(0, size - suffix)
            return (s, size - 1)
        }
        guard let s = Int64(parts[0]) else { return nil }
        if parts[1].isEmpty { return (min(s, size - 1), size - 1) }
        guard let e = Int64(parts[1]) else { return nil }
        return (min(s, size - 1), min(e, size - 1))
    }

    // MARK: - 响应

    private func respond(_ conn: NWConnection, _ code: Int, _ method: String, _ headers: [String: String], _ body: Data) {
        var h = "HTTP/1.1 \(code) \(reason(code))\r\n"
        var hh = headers
        if hh["Content-Length"] == nil { hh["Content-Length"] = "\(body.count)" }
        hh["Connection"] = "close"
        if hh["Access-Control-Allow-Origin"] == nil { hh["Access-Control-Allow-Origin"] = "*" }
        for (k, v) in hh { h += "\(k): \(v)\r\n" }
        h += "\r\n"
        var data = Data(h.utf8)
        if method != "HEAD" { data.append(body) }
        conn.send(content: data, completion: .contentProcessed { _ in conn.cancel() })
    }

    private func reason(_ code: Int) -> String {
        switch code {
        case 200: return "OK"
        case 206: return "Partial Content"
        case 400: return "Bad Request"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 416: return "Range Not Satisfiable"
        case 502: return "Bad Gateway"
        default: return "Error"
        }
    }

    // MARK: - 辅助函数 / 书签

    private static func proxyHostOk(_ host: String) -> Bool {
        let h = host.lowercased()
        for s in proxyHosts { if h == s || h.hasSuffix("." + s) { return true } }
        return false
    }

    private static func auxReferer(_ host: String) -> String? {
        let h = host.lowercased()
        if h.hasSuffix("hentaiasmr.moe") { return "https://hentaiasmr.moe/" }
        if h.hasSuffix("asmrhentai.net") { return "https://asmrhentai.net/" }
        if h.hasSuffix("weeab0o.xyz") || h.hasSuffix("weeabo0.xyz") { return "https://japaneseasmr.com/" }
        if h.hasSuffix("jasmr.net") { return "https://www.jasmr.net/" }
        if h.hasSuffix("cloudintech.net") || h.hasSuffix("asmr18.fans") { return "https://asmr18.fans/" }
        if h.hasSuffix("asmrmoon.com") { return "https://asmrmoon.com/" }
        return nil
    }

    private static func mimeOf(_ ext: String) -> String {
        switch ext {
        case "mp3": return "audio/mpeg"
        case "m4a", "aac": return "audio/mp4"
        case "wav": return "audio/wav"
        case "flac": return "audio/flac"
        case "ogg", "opus": return "audio/ogg"
        case "vtt": return "text/vtt"
        case "srt", "lrc", "ass", "ssa", "smi", "sami", "sub", "txt", "json", "xml", "sbv", "stl", "dfxp": return "text/plain; charset=utf-8"
        case "ttml": return "application/ttml+xml"
        default: return "application/octet-stream"
        }
    }

    static func b64urlEncode(_ s: String) -> String {
        Data(s.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func b64urlDecode(_ s: String) -> String? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        guard let d = Data(base64Encoded: t) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func folderMap() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: "selene_local_folders") as? [String: String]) ?? [:]
    }

    static func saveFolder(id: String, bookmark: Data) {
        var m = folderMap()
        m[id] = bookmark.base64EncodedString()
        UserDefaults.standard.set(m, forKey: "selene_local_folders")
    }

    static func resolveFolder(_ id: String) -> URL? {
        guard let b64 = folderMap()[id], let data = Data(base64Encoded: b64) else { return nil }
        var stale = false
        if let u = try? URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) {
            return u
        }
        return nil
    }

    static func resolveLocalToken(_ token: String) -> (URL, String)? {
        let prefix = "ioslocal://"
        guard token.hasPrefix(prefix) else { return nil }
        let rest = String(token.dropFirst(prefix.count))
        guard let slash = rest.firstIndex(of: "/") else { return nil }
        let id = String(rest[..<slash])
        let encoded = String(rest[rest.index(after: slash)...])
        guard let rel = b64urlDecode(encoded), !rel.isEmpty, let folder = resolveFolder(id) else { return nil }
        return (folder, rel)
    }
}
