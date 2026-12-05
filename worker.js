/**
 * 流量监控 · Cloudflare Worker 一体化网关
 *  - /api/*  → 转发到 http://flow.mxzu.net（原站接口，http → https 的桥梁）
 *  - 其它    → 转发到 GitHub Pages 上的页面
 * 这样页面和接口同源，浏览器没有跨域/混合内容限制。
 *
 * 部署：cloudflare.com → Workers & Pages → Create Worker → 粘贴本文件 → Deploy
 * 然后把生成的 https://xxx.workers.dev 打开即可
 */

const API_UPSTREAM = "http://flow.mxzu.net";
const PAGE_ORIGIN  = "https://rkd2vs6248-blip.github.io/flow-monitor-ios";

function cors() {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "content-type",
    "Access-Control-Allow-Methods": "GET,POST,PATCH,DELETE,OPTIONS"
  };
}

export default {
  async fetch(request) {
    const url = new URL(request.url);

    // 跨域预检
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: cors() });
    }

    // 1) 接口：转发到原站
    if (url.pathname.startsWith("/api/")) {
      const target = API_UPSTREAM + url.pathname + url.search;
      const init = {
        method: request.method,
        headers: { "Content-Type": "application/json", "User-Agent": "flow-gateway" }
      };
      if (request.method !== "GET" && request.method !== "HEAD") {
        init.body = await request.text();
      }
      try {
        const res = await fetch(target, init);
        const body = await res.text();
        return new Response(body, {
          status: res.status,
          headers: Object.assign({ "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" }, cors())
        });
      } catch (e) {
        return new Response(JSON.stringify({ code: 599, msg: "上游不可达: " + e.message }), {
          status: 502,
          headers: Object.assign({ "Content-Type": "application/json" }, cors())
        });
      }
    }

    // 2) 页面：转发到 GitHub Pages
    const pageUrl = PAGE_ORIGIN + (url.pathname === "/" ? "/index.html" : url.pathname) + url.search;
    try {
      const res = await fetch(pageUrl);
      return new Response(res.body, {
        status: res.status,
        headers: {
          "Content-Type": res.headers.get("Content-Type") || "text/html; charset=utf-8",
          "Cache-Control": "no-cache"
        }
      });
    } catch (e) {
      return new Response("page upstream error: " + e.message, { status: 502, headers: { "Content-Type": "text/plain; charset=utf-8" } });
    }
  }
};
