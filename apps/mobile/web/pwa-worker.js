const scope = self.registration.scope;
const cacheName = 'smart-mistake-book:' + scope + ':v1';
const fontCacheName = cacheName + ':fallback-fonts';
const shell = new URL('index.html', scope).href;
const fontManifest = 'assets/FontManifest.json';

const appFiles = [
  'index.html',
  'flutter_bootstrap.js',
  'main.dart.js',
  'manifest.json',
  'favicon.png',
  'icons/apple-touch-icon-180.png',
  'icons/Icon-192.png',
  'icons/Icon-512.png',
  'icons/Icon-maskable-192.png',
  'icons/Icon-maskable-512.png',
  'sqlite3.wasm',
  'drift_worker.js',
  'canvaskit/canvaskit.js',
  'canvaskit/canvaskit.wasm',
  'canvaskit/chromium/canvaskit.js',
  'canvaskit/chromium/canvaskit.wasm',
  fontManifest,
  'assets/AssetManifest.bin.json',
  'assets/shaders/ink_sparkle.frag',
  'assets/shaders/stretch_effect.frag',
  'assets/packages/material_ui/shaders/ink_sparkle.frag',
];

const appUrls = new Set(appFiles.map((path) => new URL(path, scope).href));

function reloadRequest(path) {
  return new Request(new URL(path, scope), { cache: 'reload' });
}

self.addEventListener('install', (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(cacheName);
    await cache.addAll(appFiles.map(reloadRequest));
    const manifest = await cache.match(new URL(fontManifest, scope));
    const families = await manifest.json();
    const fonts = families.flatMap(({ fonts }) => fonts.map(({ asset }) => asset));
    await cache.addAll([...new Set(fonts)].map((asset) => reloadRequest('assets/' + asset)));
  })());
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

function isFallbackFont(url) {
  return /^https:\/\/fonts\.gstatic\.com\/s\/.+\.(woff2|ttf|otf)$/.test(url);
}

async function fallbackFont(request) {
  const cache = await caches.open(fontCacheName);
  const cached = await cache.match(request);
  if (cached) return cached;
  const response = await fetch(request);
  if (response.ok) await cache.put(request, response.clone()).catch(console.warn);
  return response;
}

self.addEventListener('message', (event) => {
  if (event.data?.type === 'cache-fallback-fonts') {
    const urls = event.data.urls.filter(isFallbackFont);
    event.waitUntil(Promise.allSettled(urls.map((url) => fallbackFont(new Request(url)))));
  }
});

async function networkFirst(request, cacheKey) {
  const cache = await caches.open(cacheName);
  try {
    const response = await fetch(request);
    if (response.ok) {
      if (cacheKey) await cache.put(cacheKey, response.clone()).catch(console.warn);
      return response;
    }
    if (response.status < 500) return response;
  } catch (error) {
    // Use the application's last cached copy if the network is unavailable.
  }
  return (await cache.match(cacheKey ?? shell)) ?? Response.error();
}

self.addEventListener('fetch', (event) => {
  const { request } = event;
  if (request.method !== 'GET' || request.headers.has('Range')) return;
  if (isFallbackFont(request.url)) {
    event.respondWith(fallbackFont(request));
    return;
  }
  if (!request.url.startsWith(scope)) return;
  const url = new URL(request.url);
  url.search = '';
  if (request.mode === 'navigate') {
    const cacheKey = url.href === scope || url.href === shell ? shell : null;
    event.respondWith(networkFirst(request, cacheKey));
  } else if (
    appUrls.has(url.href) ||
    url.href.startsWith(scope + 'assets/') ||
    url.href.startsWith(scope + 'canvaskit/')
  ) {
    event.respondWith(networkFirst(request, url.href));
  }
});
