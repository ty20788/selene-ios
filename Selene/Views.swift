import SwiftUI
import WebKit
import AVFoundation

struct WebContainer: UIViewRepresentable {
    let model: AppModel
    func makeUIView(context: Context) -> WKWebView {
        model.webView
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        ZStack {
            Color(red: 0.027, green: 0.043, blue: 0.078).ignoresSafeArea()
            WebContainer(model: model)
            if let url = model.verifyURL {
                VerifyView(url: url) {
                    model.finishVerify()
                }
            }
            if let url = model.loginURL {
                LoginView(url: url) {
                    model.finishSiteLogin()
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .default, options: [])
        }
    }
}

struct VerifyView: View {
    let url: URL
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("过一下安全验证，然后点「完成」回去")
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                Spacer()
                Button("完成") { onClose() }
                    .font(.system(size: 14, weight: .semibold))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(red: 0.07, green: 0.09, blue: 0.16))
            VerifyWeb(url: url)
        }
        .background(Color.black)
        .ignoresSafeArea(edges: .bottom)
    }
}

struct LoginView: View {
    let url: URL
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("登录完成后点「完成」回来")
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                Spacer()
                Button("完成") { onClose() }
                    .font(.system(size: 14, weight: .semibold))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(red: 0.07, green: 0.09, blue: 0.16))
            VerifyWeb(url: url)
        }
        .background(Color.black)
        .ignoresSafeArea(edges: .bottom)
    }
}

struct VerifyWeb: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.websiteDataStore = .default()
        let w = WKWebView(frame: .zero, configuration: cfg)
        // 和隐藏 WebView 一样用自带 UA，避免 Cloudflare 反复挑战
        w.load(URLRequest(url: url))
        return w
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
