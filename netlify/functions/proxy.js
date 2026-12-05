// Netlify Function：把 /api/* 转发到 http://flow.mxzu.net/api/*
// 让 https 站点能访问 http 接口，且页面与接口同源
exports.handler = async (event) => {
  const qs = Object.assign({}, event.queryStringParameters || {});
  const sub = qs.path || "";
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
      body: JSON.stringify({ code: 599, msg: "upstream: " + String(e) })
    };
  }
};
