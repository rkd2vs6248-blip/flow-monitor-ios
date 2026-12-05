// 流量监控 PWA：页面走网络优先、失败回退缓存；接口永不缓存
const CACHE = 'flow-monitor-v1';
const ASSETS = ['./', './index.html', './manifest.json'];

self.addEventListener('install', (e) => {
  e.waitUntil(
    caches.open(CACHE).then((c) => c.addAll(ASSETS).catch(() => {})).then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;

  let path = '';
  try { path = new URL(req.url).pathname; } catch (_) { return; }

  // 接口、第三方查询一律不缓存
  if (path.startsWith('/api/') || path.indexOf('/.netlify/functions/') >= 0) return;
  const host = (() => { try { return new URL(req.url).hostname; } catch (_) { return ''; } })();
  if (host && host !== self.location.hostname) return;

  e.respondWith(
    fetch(req)
      .then((res) => {
        const copy = res.clone();
        caches.open(CACHE).then((c) => c.put(req, copy)).catch(() => {});
        return res;
      })
      .catch(() =>
        caches.match(req).then((hit) => hit || caches.match('./index.html') || caches.match('./'))
      )
  );
});
