import SwiftUI

// MARK: - 根视图

struct RootView: View {
    @EnvironmentObject var store: FlowStore

    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("概览", systemImage: "speedometer") }
            HistoryView()
                .tabItem { Label("历史", systemImage: "chart.bar.xaxis") }
            AccountsView()
                .tabItem { Label("账号", systemImage: "person.crop.circle") }
        }
    }
}

// MARK: - 概览

struct DashboardView: View {
    @EnvironmentObject var store: FlowStore
    @StateObject private var speed = NetSpeedModel()
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationView {
            List {
                if store.accounts.count > 1 {
                    Section {
                        Picker("当前账号", selection: Binding(
                            get: { store.selectedID ?? UUID() },
                            set: { store.selectedID = $0; store.save() }
                        )) {
                            ForEach(store.accounts) { a in
                                Text(a.displayName).tag(a.id)
                            }
                        }
                    }
                }

                if let acc = store.selected {
                    Section {
                        HStack {
                            Label(acc.displayName, systemImage: acc.platform == "telecom" ? "antenna.radiowaves.left.and.right" : "wifi")
                            Spacer()
                            Text(store.host.title).font(.caption).foregroundColor(.secondary)
                        }
                        if let t = store.lastUpdate {
                            HStack {
                                Text("更新时间")
                                Spacer()
                                Text(t.formatted(date: .omitted, time: .standard))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section("关键流量") {
                    KeyFlowRow(title: "免流流量", item: KeyFlow.classify(store.flowItems).ml)
                    KeyFlowRow(title: "跳点流量", item: KeyFlow.classify(store.flowItems).td)
                }

                Section {
                    HStack {
                        Text("下行 " + fmtSpeed(speed.down)).font(.caption2).foregroundColor(.secondary)
                        Text("上行 " + fmtSpeed(speed.up)).font(.caption2).foregroundColor(.secondary)
                        Spacer()
                        Button {
                            if let u = URL(string: "trollspeed://") { openURL(u) }
                        } label: {
                            Text("悬浮窗").font(.caption2)
                        }
                    }
                }

                if let err = store.error {
                    Section {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .font(.footnote)
                    }
                }

                if !store.flowItems.isEmpty {
                    Section("套餐") {
                        ForEach(Array(store.flowItems.enumerated()), id: \.offset) { pair in
                            FlowCard(dict: pair.element)
                        }
                    }
                }

                if !store.info.isEmpty {
                    Section("账户信息") {
                        ForEach(store.info.orderedKeys, id: \.self) { k in
                            if !(store.info[k] is [String: Any]) && !(store.info[k] is [Any]) {
                                HStack {
                                    Text(k).foregroundColor(.secondary)
                                    Spacer()
                                    Text(Fmt.text(store.info[k])).multilineTextAlignment(.trailing)
                                }
                                .font(.footnote)
                            }
                        }
                    }
                }

                if store.flowItems.isEmpty && store.info.isEmpty && store.error == nil {
                    Section {
                        Text("点右上角刷新拉取流量数据")
                            .foregroundColor(.secondary)
                    }
                }

                Section {
                    Button {
                        Task { await store.refresh() }
                    } label: {
                        HStack {
                            Spacer()
                            if store.loading { ProgressView().padding(.trailing, 4) }
                            Text(store.loading ? "查询中…" : "刷新")
                            Spacer()
                        }
                    }
                    .disabled(store.loading)

                    NavigationLink("原始数据（调试）") {
                        RawJSONView()
                    }
                }
            }
            .navigationTitle("流量监控")
            .refreshable { await store.refresh() }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await store.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(store.loading)
                }
            }
            .task {
                if store.flowItems.isEmpty { await store.refresh() }
            }
            .onAppear { speed.start() }
            .onDisappear { speed.stop() }
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - 套餐卡片

struct FlowCard: View {
    let dict: [String: Any]

    var title: String {
        for k in ["title", "name", "productName", "planName", "typeName"] {
            if let s = dict[k] as? String, !s.isEmpty { return s }
        }
        return "资源"
    }

    var used: Double? {
        for k in ["used", "usedFlow", "usedValue", "use", "usedTraffic"] {
            if let v = Fmt.number(dict[k]) { return v }
        }
        return nil
    }

    var total: Double? {
        for k in ["total", "totalFlow", "totalValue", "all", "amount"] {
            if let v = Fmt.number(dict[k]) { return v }
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let p = Fmt.number(dict["percent"]) {
                    Text(String(format: "%.1f%%", p))
                        .font(.caption).foregroundColor(.secondary)
                }
            }

            if used != nil || total != nil {
                HStack(spacing: 14) {
                    if let u = used {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("已用").font(.caption2).foregroundColor(.secondary)
                            Text(Fmt.bytes(u)).font(.subheadline).bold()
                        }
                    }
                    if let t = total {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("总量").font(.caption2).foregroundColor(.secondary)
                            Text(Fmt.bytes(t)).font(.subheadline)
                        }
                    }
                    if let u = used, let t = total, t > 0 {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("剩余").font(.caption2).foregroundColor(.secondary)
                            Text(Fmt.bytes(max(0, t - u))).font(.subheadline)
                                .foregroundColor((t - u) / t < 0.1 ? .red : .primary)
                        }
                    }
                }
            }

            // 其余字段
            ForEach(dict.orderedKeys, id: \.self) { k in
                if !["title", "name", "productName", "planName", "typeName",
                     "used", "usedFlow", "usedValue", "use", "usedTraffic",
                     "total", "totalFlow", "totalValue", "all", "amount", "percent"].contains(k) {
                    let v = dict[k]
                    if !(v is [String: Any]) && !(v is [Any]) {
                        HStack {
                            Text(k).font(.caption2).foregroundColor(.secondary)
                            Spacer()
                            Text(Fmt.time(v)).font(.caption2)
                        }
                    } else if let sub = v as? [String: Any] {
                        HStack {
                            Text(k).font(.caption2).foregroundColor(.secondary)
                            Spacer()
                            Text("\(sub.count) 项").font(.caption2)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 历史

struct HistoryView: View {
    @EnvironmentObject var store: FlowStore

    var body: some View {
        NavigationView {
            List {
                if store.history.isEmpty {
                    Section {
                        Text(store.historyLoading ? "加载中…" : "暂无历史，下拉刷新或点刷新")
                            .foregroundColor(.secondary)
                    }
                } else {
                    Section {
                        MiniChart(points: values.map { $0.1 })
                            .frame(height: 120)
                    }
                    Section("记录（\(store.history.count) 条）") {
                        ForEach(Array(store.history.enumerated()), id: \.offset) { pair in
                            let item = pair.element
                            HStack {
                                Text(Fmt.time(item["time"] ?? item["createTime"] ?? item["date"] ?? item["updateTime"]))
                                    .font(.caption)
                                Spacer()
                                Text(Fmt.text(item["flow"] ?? item["used"] ?? item["totalFlow"] ?? item["value"]))
                                    .font(.caption).bold()
                            }
                        }
                    }
                }
            }
            .navigationTitle("历史")
            .refreshable { await store.loadHistory() }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await store.loadHistory() }
                    } label: { Image(systemName: "arrow.clockwise") }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    var values: [(String, Double)] {
        store.history.compactMap { (item: [String: Any]) -> (String, Double)? in
            let t = Fmt.time(item["time"] ?? item["createTime"] ?? item["date"])
            for k in ["flow", "used", "totalFlow", "value"] {
                if let n = Fmt.number(item[k]) { return (t, n) }
            }
            return nil
        }
    }
}

struct MiniChart: View {
    let points: [Double]

    var body: some View {
        GeometryReader { geo in
            let maxV = max(points.max() ?? 1, 1)
            let w = geo.size.width / CGFloat(max(points.count, 1))
            Path { p in
                guard points.count > 1 else { return }
                for (i, v) in points.enumerated() {
                    let x = CGFloat(i) * w + w / 2
                    let y = geo.size.height - CGFloat(v / maxV) * (geo.size.height - 10)
                    if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                    else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(Color.accentColor, lineWidth: 2)
        }
    }
}

// MARK: - 原始数据

struct RawJSONView: View {
    @EnvironmentObject var store: FlowStore

    var text: String {
        var d: [String: Any] = [:]
        d["host"] = store.host.base
        d["info"] = store.info
        d["now"] = store.now
        if let data = try? JSONSerialization.data(withJSONObject: d,
                                                  options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]),
           let s = String(data: data, encoding: .utf8) {
            return s
        }
        return "{}"
    }

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("原始数据")
    }
}

// MARK: - 账号列表

struct AccountsView: View {
    @EnvironmentObject var store: FlowStore
    @State private var editing: FlowAccount?
    @State private var adding = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(store.accounts) { a in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.displayName).font(.body)
                                Text(a.mobile).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            if store.selectedID == a.id {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            store.selectedID = a.id
                            store.save()
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.remove(a)
                            } label: { Label("删除", systemImage: "trash") }
                            Button {
                                editing = a
                            } label: { Label("编辑", systemImage: "pencil") }
                        }
                    }
                } header: {
                    Text("账号")
                } footer: {
                    Text("密码只在本地用于计算接口签名，保存在 UserDefaults。")
                }

                Section("获取联通 Cookie / Token") {
                    NavigationLink("打开抓取页（联通）") {
                        CookieGrabView()
                    }
                    Link("获取电信 Token（网页）", destination: URL(string: "http://api.67cc.xyz/China_Telecom.php")!)
                }

                Section("接口域名") {
                    Picker("当前域名", selection: Binding(
                        get: { store.host },
                        set: { store.host = $0; store.save() }
                    )) {
                        ForEach(ApiHost.allCases) { h in
                            Text("\(h.title) · \(h.base)").tag(h)
                        }
                    }
                    Toggle("失败自动换域名", isOn: $store.autoFallback)
                }
            }
            .navigationTitle("账号")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        adding = true
                    } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $adding) {
                AccountEditView(account: FlowAccount(), onSave: { store.upsert($0) })
                    .environmentObject(store)
            }
            .sheet(item: $editing) { acc in
                AccountEditView(account: acc, onSave: { store.upsert($0) })
                    .environmentObject(store)
            }
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - 编辑账号

struct AccountEditView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: FlowStore

    @State var account: FlowAccount
    var onSave: (FlowAccount) -> Void

    @State private var busy = false
    @State private var msg = ""
    @State private var showGrab = false

    init(account: FlowAccount, onSave: @escaping (FlowAccount) -> Void) {
        _account = State(initialValue: account)
        self.onSave = onSave
    }

    var body: some View {
        NavigationView {
            Form {
                Section("账号") {
                    Picker("运营商", selection: $account.platform) {
                        Text("联通").tag("unicom")
                        Text("电信").tag("telecom")
                    }
                    TextField("手机号", text: $account.mobile)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                    SecureField("密码 / 查询密码", text: $account.password)
                    TextField("备注（可选）", text: $account.alias)
                }

                Section {
                    TextField("Cookie（联通 cookie 模式用）", text: $account.cookie, axis: .vertical)
                        .lineLimit(2...4)
                    TextField("Token（电信 token / appId）", text: $account.token)
                        .lineLimit(1...3)
                    Picker("模式", selection: $account.mode) {
                        Text("1 密码").tag(1)
                        Text("2 Cookie/Token").tag(2)
                    }
                } header: {
                    Text("备用凭据")
                } footer: {
                    Text("先用密码模式。密码模式报错、或服务端要求 cookie 时再填这些。")
                }

                Section {
                    Button {
                        showGrab = true
                    } label: {
                        Label("从网页抓取 Cookie", systemImage: "safari")
                    }
                }

                Section {
                    Button {
                        onSave(account)
                        dismiss()
                    } label: {
                        Text("保存").frame(maxWidth: .infinity).bold()
                    }
                    .disabled(account.mobile.isEmpty)

                    Button {
                        Task {
                            busy = true
                            msg = ""
                            onSave(account)
                            do {
                                try await store.registerMonitor(account)
                                msg = "已提交到监控后台"
                            } catch {
                                msg = error.localizedDescription
                            }
                            busy = false
                        }
                    } label: {
                        HStack {
                            Text("保存并注册到监控后台")
                            if busy { ProgressView() }
                        }
                    }
                    .disabled(account.mobile.isEmpty || busy)

                    if !msg.isEmpty {
                        Text(msg).font(.footnote).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle(account.mobile.isEmpty ? "添加账号" : "编辑账号")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .sheet(isPresented: $showGrab) {
                CookieGrabView { text in
                    account.cookie = text
                    showGrab = false
                }
            }
        }
    }
}


// MARK: - 关键流量卡片

struct KeyFlowRow: View {
    let title: String
    let item: [String: Any]?

    var body: some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            if let it = item {
                let u = KeyFlow.used(it)
                let t = KeyFlow.total(it)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(u != nil ? Fmt.bytes(u!) : "-")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    if let t = t {
                        Text("总量 " + Fmt.bytes(t))
                            .font(.caption2).foregroundColor(.secondary)
                    }
                }
            } else {
                Text("未识别").font(.caption).foregroundColor(.secondary)
            }
        }
    }
}
