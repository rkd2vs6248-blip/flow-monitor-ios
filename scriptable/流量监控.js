// 流量监控 · Scriptable
// 用法：Scriptable 新建脚本，粘贴全部内容 → 运行 → 输入手机号+密码
// 桌面小组件：长按桌面 → + → Scriptable → 中号 → 编辑小组件 → Script 选这个脚本

// ========= 配置 =========
const HOSTS = [
  "http://flow.mxzu.net",
  "https://flow2.ggff.net",
  "http://cn-hk-cn2-1-frp.lunovaw.cn:11111"
];
const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) FlowMonitor/1.0";
const KEY_ACC = "flow.acc";

// ========= md5（服务端签名用） =========
function utf8(s) {
  const enc = encodeURIComponent(s);
  const out = [];
  for (let i = 0; i < enc.length; i++) {
    const c = enc[i];
    if (c === "%") { out.push(parseInt(enc.substr(i + 1, 2), 16)); i += 2; }
    else out.push(enc.charCodeAt(i));
  }
  return out;
}
function md5bytes(b) {
  const S = [7,12,17,22,7,12,17,22,7,12,17,22,7,12,17,22,
             5,9,14,20,5,9,14,20,5,9,14,20,5,9,14,20,
             4,11,16,23,4,11,16,23,4,11,16,23,4,11,16,23,
             6,10,15,21,6,10,15,21,6,10,15,21,6,10,15,21];
  const K = new Int32Array(64);
  for (let i = 0; i < 64; i++) K[i] = Math.floor(Math.abs(Math.sin(i + 1)) * 4294967296) | 0;
  const len = b.length, bit = len * 8;
  const n = (((len + 8) >> 6) + 1) * 16;
  const w = new Int32Array(n);
  for (let i = 0; i < len; i++) w[i >> 2] |= b[i] << ((i % 4) * 8);
  w[len >> 2] |= 0x80 << ((len % 4) * 8);
  w[n - 2] = bit;
  let a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
  for (let i = 0; i < n; i += 16) {
    let A = a0, B = b0, C = c0, D = d0;
    for (let j = 0; j < 64; j++) {
      let F, g;
      if (j < 16) { F = (B & C) | (~B & D); g = j; }
      else if (j < 32) { F = (D & B) | (~D & C); g = (5 * j + 1) % 16; }
      else if (j < 48) { F = B ^ C ^ D; g = (3 * j + 5) % 16; }
      else { F = C ^ (B | ~D); g = (7 * j) % 16; }
      const t = D; D = C; C = B;
      let x = (A + F + K[j] + w[i + g]) | 0;
      x = (x << S[j]) | (x >>> (32 - S[j]));
      B = (B + x) | 0; A = t;
    }
    a0 = (a0 + A) | 0; b0 = (b0 + B) | 0; c0 = (c0 + C) | 0; d0 = (d0 + D) | 0;
  }
  const h = v => {
    const u = new Uint8Array(new Int32Array([v]).buffer);
    let s = ""; for (const q of u) s += q.toString(16).padStart(2, "0");
    return s;
  };
  return h(a0) + h(b0) + h(c0) + h(d0);
}
function md5(s) { return md5bytes(utf8(s)); }
function sign(pwd) {
  const h = md5(pwd || "");
  return md5(h + "qwert!@#$%" + h);
}

// ========= 账号存取 =========
function loadAcc() {
  try {
    const raw = Keychain.get(KEY_ACC);
    if (raw) return JSON.parse(raw);
  } catch (e) { }
  return null;
}
function saveAcc(acc) { Keychain.set(KEY_ACC, JSON.stringify(acc)); }

async function askAccount() {
  const a = new Alert();
  a.title = "绑定账号";
  a.message = "填运营商查询用的手机号和密码";
  a.addTextField("手机号", "");
  a.addSecureTextField("查询密码", "");
  a.addAction("联通");
  a.addAction("电信");
  a.addCancelAction("取消");
  const idx = await a.presentSheet();
  if (idx === -1) return null;
  const acc = {
    mobile: (a.textFieldValue(0) || "").trim(),
    pwd: a.textFieldValue(1) || "",
    platform: idx === 1 ? "telecom" : "unicom"
  };
  if (!acc.mobile) return null;
  saveAcc(acc);
  return acc;
}

// ========= 请求 =========
async function getInfo(acc) {
  const q = "mobile=" + encodeURIComponent(acc.mobile) + "&password=" + encodeURIComponent(sign(acc.pwd));
  let lastErr = "查询失败";
  for (const h of HOSTS) {
    try {
      const req = new Request(h + "/api/get-info?" + q);
      req.headers = { "User-Agent": UA, "Accept": "application/json" };
      req.timeoutInterval = 15;
      const j = await req.loadJSON();
      if (j && j.code !== undefined && j.code !== 200) {
        lastErr = j.msg || ("code " + j.code);
        continue;
      }
      if (j && j.data) return { host: h, data: j.data };
      lastErr = "返回格式异常";
    } catch (e) {
      lastErr = String(e.message || e);
    }
  }
  throw new Error(lastErr);
}

// ========= 展示工具 =========
function num(v) {
  if (v === null || v === undefined) return null;
  const n = Number(v);
  return isNaN(n) ? null : n;
}
function pick(o, keys) {
  if (!o) return null;
  for (const k of keys) if (o[k] !== undefined && o[k] !== null) return o[k];
  return null;
}
function fmtBytes(v) {
  const n = num(v);
  if (n === null) return "-";
  const u = ["B", "KB", "MB", "GB", "TB", "PB"];
  let x = n, i = 0;
  while (x >= 1024 && i < u.length - 1) { x /= 1024; i++; }
  return (i ? x.toFixed(2) : Math.round(x)) + " " + u[i];
}
function collectItems(data) {
  const now = (data && data.now) || {};
  return []
    .concat(now.flowList || [], now.voiceList || [], now.smsList || [], now.ratableResourcePackages || []);
}
function itemTitle(it) {
  return pick(it, ["title", "name", "productName", "planName", "typeName"]) || "资源";
}
function itemUsed(it) { return num(pick(it, ["used", "usedFlow", "usedValue", "use", "usedTraffic"])); }
function itemTotal(it) { return num(pick(it, ["total", "totalFlow", "totalValue", "all", "amount"])); }

function bar(ratio) {
  const n = 12;
  const filled = Math.max(0, Math.min(n, Math.round(ratio * n)));
  return "▓".repeat(filled) + "░".repeat(n - filled);
}

// ========= 小组件 =========
function buildWidget(data, host) {
  const w = new ListWidget();
  w.backgroundColor = new Color("#0a84ff", 1);
  const items = collectItems(data);
  const title = w.addText("流量监控");
  title.textColor = Color.white();
  title.font = Font.boldSystemFont(13);
  w.addSpacer(4);

  if (!items.length) {
    const t = w.addText("暂无数据，点开脚本刷新");
    t.textColor = Color.white();
    t.font = Font.systemFont(12);
  } else {
    for (const it of items.slice(0, 2)) {
      const name = w.addText(itemTitle(it));
      name.textColor = Color.white();
      name.font = Font.systemFont(11);
      const u = itemUsed(it), t = itemTotal(it);
      if (u !== null && t !== null && t > 0) {
        const line = w.addText(bar(u / t));
        line.textColor = new Color("#ffffff", 0.85);
        line.font = Font.systemFont(11);
        const rest = w.addText("剩 " + fmtBytes(t - u));
        rest.textColor = Color.white();
        rest.font = Font.boldSystemFont(13);
      } else if (u !== null) {
        const used = w.addText("已用 " + fmtBytes(u));
        used.textColor = Color.white();
        used.font = Font.boldSystemFont(13);
      } else {
        const other = w.addText(JSON.stringify(it).slice(0, 40));
        other.textColor = Color.white();
        other.font = Font.systemFont(10);
      }
      w.addSpacer(4);
    }
  }
  const foot = w.addText((host || "").replace(/^https?:\/\//, ""));
  foot.textColor = new Color("#ffffff", 0.7);
  foot.font = Font.systemFont(9);
  return w;
}

// ========= 列表界面 =========
async function showList(res) {
  const t = new UITable();
  t.showSeparators = true;

  const header = new UITableRow();
  const h1 = header.addText("流量监控", "更新时间 " + new Date().toLocaleTimeString());
  h1.titleFont = Font.boldSystemFont(16);
  header.dismissOnSelect = false;
  t.addRow(header);

  const items = collectItems(res.data);
  for (const it of items) {
    const row = new UITableRow();
    const u = itemUsed(it), tot = itemTotal(it);
    let detail = "";
    if (u !== null) detail += "已用 " + fmtBytes(u);
    if (tot !== null) detail += (detail ? " · " : "") + "总量 " + fmtBytes(tot);
    if (u !== null && tot !== null && tot > 0) detail += "\n" + bar(u / tot);
    const cell = row.addText(itemTitle(it), detail);
    cell.titleFont = Font.boldSystemFont(14);
    row.dismissOnSelect = false;
    t.addRow(row);
  }

  const info = (res.data && res.data.info) || {};
  for (const k of Object.keys(info)) {
    if (typeof info[k] === "object" && info[k] !== null) continue;
    const row = new UITableRow();
    row.addText(String(k), String(info[k]));
    row.dismissOnSelect = false;
    t.addRow(row);
  }

  const foot = new UITableRow();
  foot.addText("数据源", (res.host || "").replace(/^https?:\/\//, ""));
  foot.dismissOnSelect = false;
  t.addRow(foot);

  await t.present();
}

// ========= 入口 =========
async function main() {
  let acc = loadAcc();
  if (!acc) {
    acc = await askAccount();
    if (!acc) { Script.complete(); return; }
  }
  try {
    const res = await getInfo(acc);
    if (config.runsInWidget) {
      const w = buildWidget(res.data, res.host);
      Script.setWidget(w);
    } else {
      await showList(res);
    }
  } catch (e) {
    if (config.runsInWidget) {
      const w = new ListWidget();
      w.backgroundColor = new Color("#ff3b30", 1);
      const t = w.addText("查询失败");
      t.textColor = Color.white();
      t.font = Font.boldSystemFont(13);
      const m = w.addText(String(e.message || e));
      m.textColor = Color.white();
      m.font = Font.systemFont(10);
      Script.setWidget(w);
    } else {
      const a = new Alert();
      a.title = "查询失败";
      a.message = String(e.message || e) + "\n\n要重新绑定账号吗？";
      a.addAction("重新绑定");
      a.addCancelAction("知道了");
      if (await a.presentAlert() === 0) {
        Keychain.remove(KEY_ACC);
        await main();
        return;
      }
    }
  }
  Script.complete();
}

await main();
