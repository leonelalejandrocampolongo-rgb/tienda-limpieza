// Service worker de AcáNomás: la app abre aunque no haya internet.
// Cambiá VERSION cada vez que publiques cambios para que los clientes reciban la versión nueva.
const VERSION = 'acanomas-v29';
const SHELL = ['./', './index.html', './manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(VERSION).then(c => c.addAll(SHELL.map(u => new Request(u, { cache:'reload' })))).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys()
    .then(keys => Promise.all(keys.filter(k => k !== VERSION).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);

  // Páginas: primero la red (precios al día), si no hay conexión, la copia guardada.
  if (req.mode === 'navigate') {
    // cache:'no-cache' evita que el navegador muestre una copia vieja de la página.
    e.respondWith(fetch(req.url, { cache:'no-cache', credentials:'same-origin' }).then(res => {
      const copy = res.clone(); caches.open(VERSION).then(c => c.put('./index.html', copy));
      return res;
    }).catch(() => caches.match('./index.html')));
    return;
  }

  // Archivos propios y tipografías: la copia guardada y se actualiza por detrás.
  if (url.origin === location.origin || url.pathname.includes('/storage/v1/object/public/guia/') || url.host.endsWith('fonts.googleapis.com') || url.host.endsWith('fonts.gstatic.com')) {
    e.respondWith(caches.open(VERSION).then(async c => {
      const hit = await c.match(req);
      const net = fetch(req).then(res => { if (res.ok || res.type === 'opaque') c.put(req, res.clone()); return res; }).catch(() => hit);
      return hit || net;
    }));
  }
});
