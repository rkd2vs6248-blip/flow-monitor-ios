import SwiftUI
import UIKit
import WebKit

// MARK: - 内置浏览器：打开联通抓取页，导出 cookie / localStorage

struct CookieGrabView: View {
    @Environment(\.dismiss) private var dismiss
    var onCapture: ((String) -> Void)? = nil

    @State private var site: CookieSite = .main
    @State private var captured = ""
    @State private var reload = UUID()
    @State private var copied = false

    init(onCapture: ((String) -> Void)? = nil) {
        self.onCapture = onCapture
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("站点", selection: $site) {
                    ForEach(CookieSite.allCases) { s in
                        Text(s.title).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                .padding(8)
                .onChange(of: site) { _ in reload = UUID() }

                WebView(url: URL(string: site.base)!, reloadID: reload, onCookie: { text in
                    captured = text
                })
                    .id(reload)
                    .overlay(alignment: .bottom) {
                        if !captured.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("已捕获到凭据，可复制到账号里")
                                    .font(.caption).foregroundColor(.secondary)
                                ScrollView {
                                    Text(captured)
                                        .font(.system(size: 11, design: .monospaced))
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(height: 110)
                            }
                            .padding(10)
                            .background(.ultraThinMaterial)
                        }
                    }

                HStack(spacing: 12) {
                    Button {
                        reload = UUID()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    Spacer()
                    if !captured.isEmpty {
                        Button {
                            UIPasteboard.general.string = captured
                            copied = true
                        } label: {
                            Label(copied ? "已复制" : "复制", systemImage: "doc.on.doc")
                        }
                        if let cb = onCapture {
                            Button {
                                cb(captured)
                            } label: {
                                Label("填入", systemImage: "arrow.down.doc")
                            }
                        }
                    }
                }
                .padding(10)
            }
            .navigationTitle("获取凭据")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

// MARK: - WKWebView 包装

struct WebView: UIViewRepresentable {
    let url: URL
    let reloadID: UUID
    var onCookie: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        wv.load(URLRequest(url: url))
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.loadedID != reloadID {
            context.coordinator.loadedID = reloadID
            uiView.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebView
        var loadedID: UUID?

        init(_ parent: WebView) {
            self.parent = parent
            self.loadedID = parent.reloadID
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            grab(webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            print("load fail:", error.localizedDescription)
        }

        private func grab(_ webView: WKWebView) {
            webView.evaluateJavaScript("document.cookie") { cookie, _ in
                var out = ""
                if let c = cookie as? String, !c.isEmpty { out += "cookie: \(c)\n" }
                webView.evaluateJavaScript("JSON.stringify(Object.fromEntries(Object.entries(localStorage)))") { ls, _ in
                    if let s = ls as? String, s != "{}" { out += "localStorage: \(s)\n" }
                    DispatchQueue.main.async {
                        if !out.isEmpty { self.parent.onCookie(out) }
                    }
                }
            }
        }
    }
}
