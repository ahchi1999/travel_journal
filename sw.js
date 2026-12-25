// 旅行手帳：離線時也能打開。資料本身由頁面存在這台裝置，這裡只存畫面檔案。
// 改 index.html 時，這裡的快取版本和 index.html 的 app-version 要一起加 1，手機才會自己換新版。
const CACHE = 'tj-shell-v6';
const SHELL = ['./', './index.html', './manifest.webmanifest', './icon-192.png', './icon-180.png', './vendor/supabase-2.121.0.js'];
self.addEventListener('install', e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL.map(u => new Request(u, { cache: 'reload' })))).then(() => self.skipWaiting())); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const req = e.request; if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.hostname.endsWith('.supabase.co')) return; // 資料請求永遠走網路
  if (req.mode === 'navigate') { // 畫面：每次都問有沒有新的（GitHub Pages 會讓瀏覽器留舊畫面 10 分鐘），沒網路才用存起來的
    e.respondWith(fetch(req.url, { cache: 'no-cache' }).then(r => r.redirected ? fetch(req) : r).then(async r => {
      if (!r.ok) return (await caches.match('./')) || r; const c = r.clone(); caches.open(CACHE).then(x => x.put('./', c)); return r;
    }).catch(() => caches.match('./')));
    return;
  }
  if (url.origin === location.origin) { // 站內檔案：先拿新的，沒網路用存起來的
    e.respondWith(fetch(req, { cache: 'no-cache' }).then(r => { if (r.ok) { const c = r.clone(); caches.open(CACHE).then(x => x.put(req, c)); } return r; }).catch(() => caches.match(req)));
    return;
  }
  e.respondWith(caches.match(req).then(hit => {
    const net = fetch(req).then(r => { if (r.ok || r.type === 'opaque') { const c = r.clone(); caches.open(CACHE).then(x => x.put(req, c)); } return r; }).catch(() => hit);
    return hit || net;
  }));
});
