//
//  WebAppView.swift
//  内嵌网页版：界面与网页版完全一致，API 由原生层转发（无 CORS 限制）
//
import SwiftUI
import WebKit

// MARK: - 自定义协议处理：app://local/* → 本地资源；app://local/api/* → 转发到 flow.mxzu.net

final class FlowSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "flowapp"
    static let host = "local"

    private let upstream = "http://flow.mxzu.net"
    private let gcUpstream = "http://get-cookie.mxzu.net"
    private var tasks: [ObjectIdentifier: URLSessionTask] = [:]
    private let lock = NSLock()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let path = url.path
        let query = url.query.map { "?" + $0 } ?? ""

        // 接口转发
        if path.hasPrefix("/api/") {
            proxy(task, base: upstream, path: path + query)
            return
        }
        if path.hasPrefix("/gc/api/") {
            proxy(task, base: gcUpstream, path: String(path.dropFirst(3)) + query)
            return
        }
        // 本地资源
        serveLocal(task, path: path)
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        let key = ObjectIdentifier(task)
        lock.lock()
        let t = tasks.removeValue(forKey: key)
        lock.unlock()
        t?.cancel()
    }

    private func serveLocal(_ task: WKURLSchemeTask, path: String) {
        let name = path == "/" || path.isEmpty ? "index" : (path as NSString).lastPathComponent
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension.isEmpty ? "html" : (name as NSString).pathExtension

        guard let file = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "web")
                ?? Bundle.main.url(forResource: base, withExtension: ext) else {
            task.didFailWithError(NSError(domain: "flow", code: 404,
                userInfo: [NSLocalizedDescriptionKey: "not found: \(path)"]))
            return
        }
        do {
            let data = try Data(contentsOf: file)
            let mime: String
            switch ext.lowercased() {
            case "html": mime = "text/html; charset=utf-8"
            case "js":   mime = "application/javascript"
            case "css":  mime = "text/css"
            case "json": mime = "application/json"
            default:     mime = "application/octet-stream"
            }
            let headers = ["Content-Type": mime,
                           "Content-Length": String(data.count),
                           "Cache-Control": "no-cache"]
            guard let resp = HTTPURLResponse(url: task.request.url!,
                                             statusCode: 200,
                                             httpVersion: "HTTP/1.1",
                                             headerFields: headers) else {
                task.didFailWithError(NSError(domain: "flow", code: 500, userInfo: nil))
                return
            }
            task.didReceive(resp)
            task.didReceive(data)
            task.didFinish()
        } catch {
            task.didFailWithError(error)
        }
    }

    private func proxy(_ task: WKURLSchemeTask, base: String, path: String) {
        guard let url = URL(string: base + path) else {
            task.didFailWithError(NSError(domain: "flow", code: 400, userInfo: nil))
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = task.request.httpMethod ?? "GET"
        req.httpBody = task.request.httpBody
        for (k, v) in task.request.allHTTPHeaderFields ?? [:] {
            if k.lowercased() == "host" || k.lowercased() == "origin" { continue }
            req.setValue(v, forHTTPHeaderField: k)
        }
        req.setValue("*/*", forHTTPHeaderField: "Accept")

        let sessionTask = URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            guard let self else { return }
            self.lock.lock()
            self.tasks.removeValue(forKey: ObjectIdentifier(task))
            self.lock.unlock()

            if let err {
                task.didFailWithError(err)
                return
            }
            guard let data, let http = resp as? HTTPURLResponse else {
                task.didFailWithError(NSError(domain: "flow", code: 502, userInfo: nil))
                return
            }
            var headers: [String: String] = ["Content-Type": "application/json; charset=utf-8",
                                             "Access-Control-Allow-Origin": "*"]
            if let ct = http.value(forHTTPHeaderField: "Content-Type") {
                headers["Content-Type"] = ct
            }
            let out = HTTPURLResponse(url: task.request.url!, statusCode: http.statusCode,
                                      httpVersion: "HTTP/1.1", headerFields: headers)!
            task.didReceive(out)
            task.didReceive(data)
            task.didFinish()
        }
        lock.lock()
        tasks[ObjectIdentifier(task)] = sessionTask
        lock.unlock()
        sessionTask.resume()
    }
}

extension UIView {
    var parentViewController: UIViewController? {
        var responder: UIResponder? = self
        while let r = responder {
            if let vc = r as? UIViewController { return vc }
            responder = r.next
        }
        return nil
    }
}

// MARK: - 存储桥：把网页 localStorage 落到 UserDefaults，启动时回灌

enum FlowStorage {
    private static let prefsKey = "flow.webstore"

    static func save(key: String, json: String) {
        var all = UserDefaults.standard.dictionary(forKey: prefsKey) as? [String: String] ?? [:]
        all[key] = json
        UserDefaults.standard.set(all, forKey: prefsKey)
    }

    static func snapshot() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: prefsKey) as? [String: String] ?? [:]
    }

    /// 在页面脚本执行前注入，恢复上次的登录状态
    static func restoreScript() -> WKUserScript? {
        let data = snapshot()
        guard !data.isEmpty else { return nil }
        var lines: [String] = ["(function(){try{"]
        for (k, v) in data {
            let kk = jsEscape(k), vv = jsEscape(v)
            lines.append("localStorage.setItem('\(kk)','\(vv)');")
        }
        lines.append("}catch(e){}})();")
        return WKUserScript(source: lines.joined(), injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    private static func jsEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
         .replacingOccurrences(of: "'", with: "\\'")
         .replacingOccurrences(of: "\n", with: "\\n")
         .replacingOccurrences(of: "\r", with: "\\r")
    }
}

// MARK: - 主界面容器

struct WebAppView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(FlowSchemeHandler(), forURLScheme: FlowSchemeHandler.scheme)
        // 自定义协议下 localStorage 可能不持久，改用原生存储兜底
        config.websiteDataStore = .default()
        config.userContentController.add(context.coordinator, name: "flowStore")
        if let script = FlowStorage.restoreScript() {
            config.userContentController.addUserScript(script)
        }
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = true
        web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator

        var comps = URLComponents()
        comps.scheme = FlowSchemeHandler.scheme
        comps.host = FlowSchemeHandler.host
        comps.path = "/index.html"
        if let url = comps.url {
            web.load(URLRequest(url: url))
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "flowStore",
                  let body = message.body as? [String: Any],
                  let key = body["key"] as? String,
                  let value = body["value"] as? String else { return }
            FlowStorage.save(key: key, json: value)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            print("[WebApp] 加载失败:", error.localizedDescription)
        }

        // MARK: - JS 弹窗兜底（WKWebView 默认会吞掉 confirm/alert）

        func webView(_ webView: WKWebView,
                     runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping () -> Void) {
            let vc = webView.parentViewController
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
            if let vc {
                vc.present(alert, animated: true)
            } else {
                completionHandler()
            }
        }

        func webView(_ webView: WKWebView,
                     runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (Bool) -> Void) {
            let vc = webView.parentViewController
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "确定", style: .destructive) { _ in completionHandler(true) })
            if let vc {
                vc.present(alert, animated: true)
            } else {
                completionHandler(false)
            }
        }

        func webView(_ webView: WKWebView,
                     runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (String?) -> Void) {
            let vc = webView.parentViewController
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { $0.text = defaultText }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            if let vc {
                vc.present(alert, animated: true)
            } else {
                completionHandler(nil)
            }
        }
    }
}
