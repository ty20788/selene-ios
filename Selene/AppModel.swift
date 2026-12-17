import Foundation
import UIKit
import WebKit
import AVFoundation
import Combine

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
        model?.hiddenFinished(kind, webView)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        model?.hiddenFinished(kind, webView)
    }
}

final class AppModel: NSObject, ObservableObject, WKScriptMessageHandler {

    @Published var verifyURL: URL?
    @Published var verifySrc = "hm"
    private(set) var webView: WKWebView!

    static let hanime = "https://hanime1.me"
    static let jm = "https://18comic.vip"
    static let iwaraSite = "https://www.iwara.tv"
    static let iwaraApi = "https://api.iwara.tv"
    static let asmrSite = "https://www.asmr.one"
    static let asmrApi = "https://api.asmr.one"
    static let updateDefault = "https://raw.githubusercontent.com/ty20788/selene-ios/main/update.json"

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

    override init() {
        super.init()

        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true

        let kvJson = Self.kvJSON()
        let shim = Self.loadText("bridge_shim") ?? ""
        let script = WKUserScript(source: "window.__KV = \(kvJson);\n" + shim,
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
        webView = w
        loadApp()
    }

    func loadApp() {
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
        case "download", "downloadApk":
            saveDownload(url: sa(args, 0), name: sa(args, 1))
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

    func saveDownload(url: String, name: String) {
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
                self?.shareText("已下载：\n" + dst.path)
            }
        }
        task.resume()
    }

    func checkUpdate() {
        let urlStr = Self.kvDict()["updateUrl"] ?? Self.updateDefault
        guard let u = URL(string: urlStr) else { return }
        URLSession.shared.dataTask(with: u) { [weak self] data, _, err in
            var res: [String: Any] = [
                "status": -1,
                "currentCode": Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0,
                "currentName": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0"
            ]
            if let data = data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                res["status"] = 200
                res["manifest"] = json
            } else {
                res["error"] = err?.localizedDescription ?? "network"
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

    static func topVC() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let win = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
        var vc = win?.rootViewController
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
}
