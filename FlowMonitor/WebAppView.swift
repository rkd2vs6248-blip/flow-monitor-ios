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
            let resp = URLResponse(url: task.request.url!, mimeType: mime,
                                   expectedContentLength: data.count, textEncodingName: "utf-8")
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

// MARK: - 主界面容器

struct WebAppView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(FlowSchemeHandler(), forURLScheme: FlowSchemeHandler.scheme)
        config.userContentController.add(context.coordinator, name: "flowAccount")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = true
        web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = context.coordinator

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

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        static let hudPrefsPath = "/var/mobile/Library/Preferences/com.yg.flowhud.plist"

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            print("[WebApp] 加载失败:", error.localizedDescription)
        }

        /// 网页登录成功后把账号写给悬浮窗（TrollStore App 有 root，可写系统配置目录）
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "flowAccount",
                  let body = message.body as? [String: Any],
                  let mobile = body["mobile"] as? String,
                  let password = body["password"] as? String,
                  !mobile.isEmpty, !password.isEmpty else { return }

            let prefs: [String: Any] = [
                "mobile": mobile,
                "password": password,
                "refresh": 180
            ]
            let ok = (prefs as NSDictionary).write(toFile: Self.hudPrefsPath, atomically: true)
            print("[WebApp] 同步悬浮窗账号:", ok ? "成功" : "失败(可能无权限)")

            // 通知 SpringBoard 里的悬浮窗立刻刷新（有 tweak 时生效）
            NotificationCenter.default.post(name: Notification.Name("FlowHUDAccountChanged"), object: nil)
        }
    }
}
