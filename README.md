# 流量监控 iOS（TrollStore / 巨魔 可装）

原生 SwiftUI App，对接你给的三套服务：查询联通/电信手机号的在用流量、历史记录，内置联通 Cookie/Token 抓取页，域名支持主站 / 备用 / 临时 frp 自动切换。

## 1. 目录

```
FlowMonitor.xcodeproj/           Xcode 工程
FlowMonitor/
  FlowMonitorApp.swift           入口
  Model.swift                    账号模型 + 接口封装 + 签名算法
  RootView.swift                 概览 / 历史 / 账号 三个页面
  WebView.swift                  内置浏览器，抓 cookie 和 localStorage
  Info.plist                     已开 ATS 明文（http 域名必须）
.github/workflows/build.yml      GitHub 一键出 ipa
```

## 2. 已经逆出来的接口（App 用的就是这些）

主站 `http://flow.mxzu.net`（Express + Vue 打包，`/api/*` 全部 CORS 开放）：

| 方法 | 路径 | 参数 |
|---|---|---|
| GET | `/api/get-info` | `mobile`、`password` |
| GET | `/api/get-history-list` | `mobile`、`password` |
| POST | `/api/login` | `platform`(unicom/telecom)、`mobile`、`password`、`cookie`、`token`、`mode`、`appId`、`threshold`、`freq`、`sendJump`、`sendLose`、`onlyCurrentInfo`、`isUpdate` |
| POST | `/api/modify-info` | `mobile`、`password`、`data{}` |
| POST | `/api/delete` | `mobile`、`password` |
| GET | `/api/get-sys-info` | 无（公开，可测连通） |

**密码不是明文传**，前端做的是：

```
h = md5(明文密码)
password = md5(h + "qwert!@#$%" + h)      // 全小写 hex
```

`Model.swift` 里的 `FlowAPI.sign()` 就是这段，别改成别的顺序，否则一律返回 `{"code":504,"msg":"手机号或密码错误"}`。

返回体：`{ "code":200, "data": { "info": {...}, "now": { "flowList":[], "voiceList":[], "smsList":[], "ratableResourcePackages":[] }, "pushChannelList":[] } }`。

历史：`{ "code":200, "data": [ {...}, ... ] }`。

页面给的 `/my?d=` 是 `base64(JSON{mobile,pwd})`，App 里没用到，想加也行。

## 3. 出 IPA（两条路，选一条）

### A. 没有 Mac：GitHub Actions 自动编（推荐）

1. 新建一个仓库，把本目录全部内容传上去（保持 `.github/workflows/build.yml` 位置不变）。
2. 打开仓库 **Actions → build-ipa → Run workflow**。
3. 等 3~5 分钟，在运行记录页底部的 **Artifacts** 下载 `FlowMonitor-ipa`，解压得到 `FlowMonitor.ipa`。

产物是**未签名**的 ipa —— 巨魔装这个正好，TrollStore 会自己用 ldid 签名。

### B. 有 Mac

```bash
open FlowMonitor.xcodeproj
```

真机运行填上自己的 Team 即可；只想出包：

```bash
xcodebuild -project FlowMonitor.xcodeproj -target FlowMonitor \
  -configuration Release -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
mkdir Payload && cp -R build/Build/Products/Release-iphoneos/FlowMonitor.app Payload/
zip -qry FlowMonitor.ipa Payload
```

## 4. 用巨魔装

1. 把 `FlowMonitor.ipa` 传到 iPhone（文件 App / AirDrop / 局域网都行）。
2. 打开 **TrollStore** → 右上角 **+** → 选这个 ipa → Install。
3. 回桌面就有「流量监控」图标。

图标已经画好了（`Assets.xcassets/AppIcon.appiconset/icon1024.png`，1024 单尺寸，Xcode 自动出全套尺寸）。想换就替换这个 png 再编一次。
非巨魔的机器（AltStore / Sideloadly / 7 天免费签名）也能装，只是要自签。

## 5. App 里怎么用

1. **账号** 页 → 右上 **+**
   - 运营商：联通 / 电信
   - 手机号 + 查询密码（就是网页端 /my 后台登录用的那组）
   - 保存
2. **概览** 页下拉刷新，显示套餐卡片（已用 / 总量 / 剩余）和账户字段；拿不到字段时进「原始数据（调试）」看接口原样返回。
3. **历史** 页下拉，出折线 + 记录列表。
4. 密码模式报错、或服务端要 cookie 时：账号里填 Cookie / Token，模式切到 2；也可以点「从网页抓取 Cookie」用内置浏览器打开 `get-cookie.mxzu.net`，页面加载完会自动读出 `document.cookie` 和 `localStorage`，点「填入」直接写进账号。
5. 域名不通时在「账号 → 接口域名」换备用 / 临时 frp；开了「失败自动换域名」会按 主站→备用→临时 顺序重试。
6. 想让服务端帮你后台监控（掉线/超阈值推送），编辑账号里点「保存并注册到监控后台」，等价于网页端添加账号。

> 电信 token 那套 (`api.67cc.xyz/China_Telecom.php`) 当前在部分网络下 DNS 解析不到，App 里做成网页入口 + Token 输入框，域名可换。

## 6. 说明

- 三个域名都是 **http 明文**，`Info.plist` 里已开 `NSAllowsArbitraryLoads`，上架审核用的包别这么干；自己装无所谓。
- 手机号和密码存在 App 沙盒的 UserDefaults 里（明文），只在本机。要更稳可以改 Keychain，`Model.swift` 里 `load()/save()` 两处替换即可。
- 服务端的字段名可能随版本变。App 对 `flowList` 等是按「常见键优先、其余全部列出」渲染的，所以字段改了也不会白屏，只是显示成原始键名。

---

## 7. 不想编译？用网页版（3 分钟，也能"装"到桌面）

`web/index.html` 是同一套功能的单文件网页版（自带 md5，接口、签名、域名切换、历史曲线全都在里面）。

1. 把 `web/index.html` 和仓库一起 push 到 GitHub。
2. 仓库 **Settings → Pages → Deploy from branch → main / root**，等 1 分钟。
3. iPhone Safari 打开 `https://<你的用户名>.github.io/<仓库名>/web/`
   → 分享 → **添加到主屏幕** → 桌面出现「流量监控」，全屏无地址栏，和原生 App 手感一样。

任何静态托管都行（Cloudflare Pages、Vercel、自己的 nginx）。不想托管也能在本机开个 `python3 -m http.server` 局域网访问。

**混合内容注意**：托管是 `https://` 时，浏览器不允许页面去请求 `http://flow.mxzu.net`（会被拦）。网页版已自动处理——在 https 下只用 `https://flow2.ggff.net`，并把另外两个 http 域名置灰。想用主站/临时 frp，就在局域网用 `http://192.168.x.x:8000` 打开，或在 iPhone 上直接用原生 App（那边 ATS 已放开，三个域名都能用）。

## 8. 接口真伪自检

```bash
curl http://flow.mxzu.net/api/get-sys-info
# {"code":200,"count":2296,...}   ← 通就说明域名活着
```

密码签名用 Python 复核：

```python
import hashlib
h = hashlib.md5(b"你的密码").hexdigest()
print(hashlib.md5((h + "qwert!@#$%" + h).encode()).hexdigest())
```
这个值和 App / 网页算出来的必须一字不差。

<!-- rebuild trigger 1796438351 -->
