import Foundation
import CryptoKit

// MARK: - 账号

struct FlowAccount: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var platform: String = "unicom"   // unicom / telecom
    var mobile: String = ""
    var password: String = ""         // 明文保存，本地重新算签名
    var token: String = ""
    var cookie: String = ""
    var appId: String = ""
    var mode: Int = 1                 // 1 密码 2 cookie/token
    var alias: String = ""

    var platformName: String { platform == "telecom" ? "电信" : "联通" }
    var maskedMobile: String {
        guard mobile.count >= 7 else { return mobile }
        let a = String(mobile.prefix(3))
        let b = String(mobile.suffix(4))
        return "\(a)****\(b)"
    }
    var displayName: String { alias.isEmpty ? "\(platformName) \(maskedMobile)" : alias }
}

// MARK: - 接口域名

enum ApiHost: String, CaseIterable, Identifiable {
    case main = "http://flow.mxzu.net"
    case backup = "https://flow2.ggff.net"
    case temp = "http://cn-hk-cn2-1-frp.lunovaw.cn:11111"

    var id: String { rawValue }
    var base: String { rawValue }
    var title: String {
        switch self {
        case .main: return "主站"
        case .backup: return "备用"
        case .temp: return "临时"
        }
    }
}

enum CookieSite: String, CaseIterable, Identifiable {
    case main = "http://get-cookie.mxzu.net"
    case backup = "https://get-cookie.flow2.ggff.net"
    case temp = "http://cn-hk-cn2-1-frp.lunovaw.cn:11112"
    var id: String { rawValue }
    var base: String { rawValue }
    var title: String {
        switch self {
        case .main: return "联通主站"
        case .backup: return "联通备用"
        case .temp: return "联通临时"
        }
    }
}

// MARK: - 错误

struct FlowError: LocalizedError {
    let msg: String
    var errorDescription: String? { msg }
}

// MARK: - 接口

enum FlowAPI {
    /// md5 hex 小写
    static func md5(_ s: String) -> String {
        Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 服务端签名：md5( md5(pwd) + "qwert!@#$%" + md5(pwd) )
    static func sign(_ password: String) -> String {
        let h = md5(password)
        return md5(h + "qwert!@#$%" + h)
    }

    @discardableResult
    static func request(host: ApiHost,
                        path: String,
                        query: [String: String] = [:],
                        body: [String: Any]? = nil) async throws -> Any {
        guard let raw = URL(string: host.base + path) else { throw FlowError(msg: "地址错误") }
        var comp = URLComponents(url: raw, resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            comp?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comp?.url else { throw FlowError(msg: "URL 构造失败") }

        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) FlowMonitor/1.0",
                     forHTTPHeaderField: "User-Agent")
        if let body = body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        }

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode < 500 else {
            throw FlowError(msg: "服务器 \( (resp as? HTTPURLResponse)?.statusCode ?? -1 )")
        }
        let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        if let d = obj as? [String: Any], let code = d["code"] as? Int, code != 200 {
            let msg = (d["msg"] as? String) ?? "code \(code)"
            throw FlowError(msg: msg)
        }
        return obj
    }
}

// MARK: - 状态

@MainActor
final class FlowStore: ObservableObject {
    @Published var accounts: [FlowAccount] = []
    @Published var selectedID: UUID?
    @Published var info: [String: Any] = [:]
    @Published var now: [String: Any] = [:]
    @Published var flowItems: [[String: Any]] = []
    @Published var history: [[String: Any]] = []
    @Published var panel = Panel()
    @Published var jumpText: String = "0KB"
    @Published var freeText: String = "0KB"

    /// 自动刷新间隔（秒），与网页版保持一致，默认跟服务端同步 180 秒
    var refreshSeconds: Double {
        let v = UserDefaults.standard.double(forKey: "flow.refresh")
        return v > 0 ? v : 180
    }
    func setRefreshSeconds(_ v: Double) {
        UserDefaults.standard.set(v, forKey: "flow.refresh")
    }
    @Published var host: ApiHost = .main
    @Published var loading = false
    @Published var historyLoading = false
    @Published var error: String?
    @Published var lastUpdate: Date?
    @Published var autoFallback = true

    private let accountsKey = "flow.accounts.v1"
    private let selectedKey = "flow.selected.v1"
    private let hostKey = "flow.host.v1"

    init() { load() }

    var selected: FlowAccount? {
        accounts.first { $0.id == selectedID } ?? accounts.first
    }

    // 持久化
    func load() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: accountsKey),
           let list = try? JSONDecoder().decode([FlowAccount].self, from: data) {
            accounts = list
        }
        if let s = d.string(forKey: selectedKey), let u = UUID(uuidString: s) { selectedID = u }
        if selectedID == nil { selectedID = accounts.first?.id }
        if let h = d.string(forKey: hostKey), let host = ApiHost(rawValue: h) { self.host = host }
    }

    func save() {
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(accounts) { d.set(data, forKey: accountsKey) }
        d.set(selectedID?.uuidString, forKey: selectedKey)
        d.set(host.rawValue, forKey: hostKey)
    }

    func upsert(_ acc: FlowAccount) {
        if let i = accounts.firstIndex(where: { $0.id == acc.id }) {
            accounts[i] = acc
        } else {
            accounts.append(acc)
            selectedID = acc.id
        }
        save()
    }

    func remove(_ acc: FlowAccount) {
        accounts.removeAll { $0.id == acc.id }
        if selectedID == acc.id { selectedID = accounts.first?.id }
        save()
    }

    // 查询当前流量
    func refresh() async {
        guard let acc = selected else {
            error = "先在「账号」里添加一个手机号"
            return
        }
        guard !loading else { return }
        loading = true
        error = nil

        let pwd = FlowAPI.sign(acc.password)
        let query = ["mobile": acc.mobile, "password": pwd]

        var order: [ApiHost] = [host]
        if autoFallback {
            order += ApiHost.allCases.filter { $0 != host }
        }

        var lastMsg = "查询失败"
        for h in order {
            do {
                let obj = try await FlowAPI.request(host: h, path: "/api/get-info", query: query)
                guard let root = obj as? [String: Any],
                      let data = root["data"] as? [String: Any] else {
                    throw FlowError(msg: "返回格式异常")
                }
                info = data["info"] as? [String: Any] ?? [:]
                now = data["now"] as? [String: Any] ?? [:]
                panel = Panel.parse(data: data)
                flowItems = Self.collectItems(now)
                jumpText = FmtMB.text(panel.jump)
                freeText = FmtMB.text(panel.freeDiff)
                FlowBridge.save(jump: jumpText, free: freeText,
                                account: acc.mobile, refresh: refreshSeconds)
                host = h
                lastUpdate = Date()
                save()
                loading = false
                return
            } catch {
                lastMsg = error.localizedDescription
                continue
            }
        }
        error = lastMsg
        loading = false
    }

    // 历史
    func loadHistory() async {
        guard let acc = selected, !historyLoading else { return }
        historyLoading = true
        error = nil
        let query = ["mobile": acc.mobile, "password": FlowAPI.sign(acc.password)]
        do {
            let obj = try await FlowAPI.request(host: host, path: "/api/get-history-list", query: query)
            if let root = obj as? [String: Any] {
                if let arr = root["data"] as? [[String: Any]] {
                    history = arr
                } else if let arr = root["data"] as? [Any] {
                    history = arr.compactMap { $0 as? [String: Any] }
                } else {
                    history = []
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
        historyLoading = false
    }

    /// 可选：把账号注册到后台监控（网页端「我的」页）
    func registerMonitor(_ acc: FlowAccount) async throws {
        let body: [String: Any] = [
            "platform": acc.platform,
            "mobile": acc.mobile,
            "password": FlowAPI.sign(acc.password),
            "cookie": acc.cookie,
            "threshold": 5,
            "token": acc.token,
            "mode": acc.mode,
            "appId": acc.appId,
            "id": "",
            "sendJump": true,
            "sendLose": true,
            "onlyCurrentInfo": false,
            "freq": 180,
            "isUpdate": false
        ]
        try await FlowAPI.request(host: host, path: "/api/login", body: body)
    }

    static func collectItems(_ now: [String: Any]) -> [[String: Any]] {
        let keys = ["flowList", "voiceList", "smsList", "ratableResourcePackages"]
        var out: [[String: Any]] = []
        for k in keys {
            if let arr = now[k] as? [[String: Any]] { out += arr }
        }
        return out
    }
}

// MARK: - 展示工具

enum Fmt {
    static func text(_ v: Any?) -> String {
        switch v {
        case nil, is NSNull: return "-"
        case let s as String: return s
        case let n as NSNumber:
            let d = n.doubleValue
            if d == d.rounded() && abs(d) < 1e15 {
                return String(format: "%.0f", d)
            }
            return String(format: "%.2f", d)
        case let b as Bool: return b ? "是" : "否"
        case let a as [Any]: return a.map { text($0) }.joined(separator: " / ")
        case let d as [String: Any]: return "\(d.count) 项"
        default: return String(describing: v!)
        }
    }

    static func number(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    /// 服务端流量数值单位不统一，给原值 + 粗换算
    static func bytes(_ v: Double?) -> String {
        guard let v = v else { return "-" }
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var x = v
        var i = 0
        while x >= 1024 && i < units.count - 1 { x /= 1024; i += 1 }
        if i == 0 { return String(format: "%.0f %@", x, units[i]) }
        return String(format: "%.2f %@", x, units[i])
    }

    static func time(_ v: Any?) -> String {
        if let s = v as? String {
            let t = s.replacingOccurrences(of: "T", with: " ").replacingOccurrences(of: "Z", with: "")
            return String(t.prefix(19))
        }
        return text(v)
    }
}

// MARK: - 字典键排序（中文语境尽量按业务优先）

extension Dictionary where Key == String, Value == Any {
    var orderedKeys: [String] {
        let priority = ["title", "name", "productName", "planName", "type",
                        "used", "usedFlow", "usedValue", "use",
                        "remain", "remainFlow", "remainValue", "left",
                        "total", "totalFlow", "totalValue", "all",
                        "percent", "rate", "unit",
                        "updateTime", "time", "createTime", "expireTime", "endTime"]
        var rest = keys.filter { !priority.contains($0) }.sorted()
        var head: [String] = []
        for p in priority where keys.contains(p) { head.append(p) }
        rest = rest.filter { !head.contains($0) }
        return head + rest
    }
}

// MARK: - 实时网速（前台）

import Darwin

enum NetSpeed {
    /// 返回 (上行字节, 下行字节) 累计值
    static func totals() -> (UInt64, UInt64) {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return (0, 0) }
        defer { freeifaddrs(first) }
        var up: UInt64 = 0
        var down: UInt64 = 0
        var p = first
        while true {
            let ifa = p.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK) {
                if let raw = ifa.ifa_data {
                    let data = raw.assumingMemoryBound(to: if_data.self)
                    up &+= UInt64(data.pointee.ifi_obytes)
                    down &+= UInt64(data.pointee.ifi_ibytes)
                }
            }
            guard let next = ifa.ifa_next else { break }
            p = next
        }
        return (up, down)
    }
}

@MainActor
final class NetSpeedModel: ObservableObject {
    @Published var up: Double = 0
    @Published var down: Double = 0
    private var timer: Timer?
    private var last: (UInt64, UInt64) = (0, 0)
    private var lastDate = Date()

    func start() {
        last = NetSpeed.totals()
        lastDate = Date()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in self.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let now = NetSpeed.totals()
        let dt = Date().timeIntervalSince(lastDate)
        guard dt > 0 else { return }
        up = Double(now.0 &- last.0) / dt
        down = Double(now.1 &- last.1) / dt
        last = now
        lastDate = Date()
    }
}

func fmtSpeed(_ bytesPerSec: Double) -> String {
    if bytesPerSec < 1024 { return String(format: "%.0f B/s", bytesPerSec) }
    if bytesPerSec < 1024 * 1024 { return String(format: "%.1f KB/s", bytesPerSec / 1024) }
    return String(format: "%.2f MB/s", bytesPerSec / 1024 / 1024)
}



// MARK: - 面板数据（字段来自 flow.mxzu.net 的 now 聚合）

struct Panel {
    var packageName: String = ""
    var time: String = ""
    var sum: Double? = nil
    var freeFlow: Double? = nil
    var generalFlow: Double = 0
    var usedGeneralFlow: Double = 0
    var remainGeneralFlow: Double = 0
    var totalFreeFlow: Double = 0
    var usedFreeFlow: Double = 0
    var remainFreeFlow: Double = 0
    var publicFreeFlow: Double = 0
    var jump: Double? = nil
    var freeDiff: Double? = nil
    var gm: [[String: Any]] = []
    var flowList: [[String: Any]] = []

    static func parse(data: [String: Any]) -> Panel {
        var p = Panel()
        let now = data["now"] as? [String: Any] ?? [:]
        p.packageName = (now["packageName"] as? String) ?? ""
        p.time = (now["time"] as? String) ?? ""
        p.sum = Fmt.number(now["sum"])
        p.freeFlow = Fmt.number(now["freeFlow"])
        p.generalFlow = Fmt.number(now["generalFlow"]) ?? 0
        p.usedGeneralFlow = Fmt.number(now["usedGeneralFlow"]) ?? 0
        p.remainGeneralFlow = Fmt.number(now["allRemainUsedGeneralFlow"]) ?? 0
        p.totalFreeFlow = Fmt.number(now["totalFreeFlow"]) ?? 0
        p.usedFreeFlow = Fmt.number(now["usedFreeFlow"]) ?? 0
        p.remainFreeFlow = Fmt.number(now["allRemainUsedFreeFlow"]) ?? 0
        p.publicFreeFlow = Fmt.number(now["publicFreeFlow"]) ?? 0
        p.gm = (now["gmList"] as? [[String: Any]]) ?? []
        // 跳点/免流在 data 顶层
        p.jump = Fmt.number(data["differentFlow"])
        p.freeDiff = Fmt.number(data["differentFreeFlow"])
        return p
    }
}

enum FmtMB {
    static func text(_ v: Double?) -> String {
        guard let v = v, v.isFinite, v >= 0 else { return "-" }
        if v < 1 { return String(format: "%.0f KB", v * 1024) }
        if v < 1024 { return String(format: "%.1f MB", v) }
        if v < 1024 * 1024 { return String(format: "%.2f GB", v / 1024) }
        return String(format: "%.2f TB", v / 1024 / 1024)
    }
}

// MARK: - 与小组件共享（App Group 在 TrollStore 下可能不可用，失败也不影响主功能）

enum FlowBridge {
    static let suiteName = "group.com.yg.flowmonitor"

    static func save(jump: String, free: String, account: String, refresh: Double) {
        guard let d = UserDefaults(suiteName: suiteName) else { return }
        d.set(jump, forKey: "flow.jump")
        d.set(free, forKey: "flow.free")
        d.set(account, forKey: "flow.account")
        d.set(refresh, forKey: "flow.refresh")
        d.set(Date().timeIntervalSince1970, forKey: "flow.updated")
    }

    static func load() -> (jump: String, free: String, refresh: Double) {
        guard let d = UserDefaults(suiteName: suiteName) else { return ("0KB", "0KB", 180) }
        return (d.string(forKey: "flow.jump") ?? "0KB",
                d.string(forKey: "flow.free") ?? "0KB",
                d.double(forKey: "flow.refresh"))
    }
}


// MARK: - 套餐分类汇总（与网页版一致）

struct PackageSum {
    var generalTotal: Double = 0   // 月套餐总额度（KB）
    var generalUsed: Double = 0    // 通用已用（含日租宝）
    var freeTotal: Double = 0      // 定向额度合计
    var freeUsed: Double = 0       // 定向已用
    var freeUnlimited: Bool = false
    var dayCount: Int = 0
    var dayUsed: Double = 0
    var dayQuota: Double = 0
}

extension Panel {
    private static let freeWords = ["定向", "免流", "畅爽", "专属", "专用"]
    private static let genWords  = ["通用", "语音", "短信", "国际", "港澳台"]
    private static let dayWords  = ["日租宝", "日租", "日包", "一天"]

    static func isDay(_ name: String) -> Bool {
        dayWords.contains { name.contains($0) }
    }

    static func isFree(_ name: String) -> Bool {
        guard !isDay(name) else { return false }
        let hasFree = freeWords.contains { name.contains($0) }
        let hasGen  = genWords.contains  { name.contains($0) }
        return hasFree && !hasGen
    }

    /// 从名字里解析日租宝额度，如「1元1G」→ 1024MB
    static func dayQuotaFromName(_ name: String) -> Double {
        let pattern = "([0-9]+(?:\\.[0-9]+)?)\\s*([GM])"
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return 0 }
        let range = NSRange(name.startIndex..., in: name)
        guard let m = re.firstMatch(in: name, options: [], range: range), m.numberOfRanges >= 3,
              let vRange = Range(m.range(at: 1), in: name),
              let uRange = Range(m.range(at: 2), in: name),
              let v = Double(name[vRange]) else { return 0 }
        let unit = String(name[uRange]).uppercased()
        return unit == "G" ? v * 1024 : v
    }

    func summarize() -> PackageSum {
        var r = PackageSum()

        for it in flowList {
            let name = ((it["feePolicyName"] as? String) ?? "") + " " + ((it["addUpItemName"] as? String) ?? "")
            let total = Fmt.number(it["total"]) ?? 0
            let used = Fmt.number(it["use"]) ?? 0

            if Panel.isDay(name) {
                r.dayCount += 1
                r.dayUsed += used
                let q = total > 0 ? total : Panel.dayQuotaFromName(name)
                if q > 0 { r.dayQuota += q }
                continue
            }
            if Panel.isFree(name) {
                r.freeUsed += used
                if total <= 0 { r.freeUnlimited = true } else { r.freeTotal += total }
            } else {
                if total > 0 { r.generalTotal += total; r.generalUsed += used }
            }
        }

        // 没有 flowList 时退回接口汇总字段
        if flowList.isEmpty {
            r.generalTotal = generalFlow
            r.generalUsed = usedGeneralFlow
            r.freeUsed = usedFreeFlow
            r.freeTotal = usedFreeFlow + remainFreeFlow
            r.freeUnlimited = remainFreeFlow <= 0
        }
        return r
    }
}
