/**
 * 流量监控 · Cloudflare Worker 反向代理
 * 作用：把 http://flow.mxzu.net 变成 https 地址，让 GitHub Pages 上的 https 页面能调用
 *
 * 部署：cloudflare.com → Workers & Pages → Create Worker → 粘贴本文件 → Deploy
 * 然后把生成的 https://xxx.workers.dev 填进 App 的「配置 → 接口域名 → 自定义接口地址」
 */

const UPSTREAM = "http://flow.mxzu.net";

function corsHeaders() {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "content-type",
    "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
    "Cache-Control": "no-store"
  };
}

export default {
  async fetch(request) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }

    const url = new URL(request.url);
    const target = UPSTREAM + url.pathname + url.search;

    const init = {
      method: request.method,
      headers: { "Content-Type": "application/json", "User-Agent": "flow-monitor-proxy" }
    };
    if (request.method !== "GET" && request.method !== "HEAD") {
      init.body = await request.text();
    }

    try {
      const res = await fetch(target, init);
      const body = await res.text();
      return new Response(body, {
        status: res.status,
        headers: Object.assign({ "Content-Type": "application/json; charset=utf-8" }, corsHeaders())
      });
    } catch (e) {
      return new Response(JSON.stringify({ code: 599, msg: "proxy error: " + e.message }), {
        status: 502,
        headers: Object.assign({ "Content-Type": "application/json" }, corsHeaders())
      });
    }
  }
};
