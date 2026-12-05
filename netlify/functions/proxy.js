// Netlify Function：把 /api/* 转发到 http://flow.mxzu.net/api/*
// 路径从 rawUrl / query 双重解析，兼容 Netlify 的 redirect 行为
exports.handler = async (event) => {
  const qs = Object.assign({}, event.queryStringParameters || {});
  let sub = "";

  // 1) 优先从原始 URL 里取 /api/ 后面的部分
  const raw = event.rawUrl || event.headers["x-nf-original-url"] || "";
  const m = raw.match(/\/api\/([^?#]*)/);
  if (m) sub = m[1];

  // 2) 退路：redirect 传过来的 ?path=
  if (!sub && qs.path) sub = qs.path;
  delete qs.path;

  const q = new URLSearchParams(qs).toString();
  const url = "http://flow.mxzu.net/api/" + sub + (q ? "?" + q : "");

  const init = {
    method: event.httpMethod,
    headers: { "Content-Type": "application/json", "User-Agent": "flow-gateway" }
  };
  if (event.httpMethod !== "GET" && event.httpMethod !== "HEAD" && event.body) {
    init.body = event.body;
  }

  try {
    const res = await fetch(url, init);
    const text = await res.text();
    return {
      statusCode: res.status,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Access-Control-Allow-Origin": "*",
        "Cache-Control": "no-store"
      },
      body: text
    };
  } catch (e) {
    return {
      statusCode: 502,
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      body: JSON.stringify({ code: 599, msg: "upstream: " + String(e), tried: url })
    };
  }
};
