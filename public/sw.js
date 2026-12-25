// Notifications only: it shows a push and opens Academix when tapped. It never touches page loading or caching,
// so it can never serve an old version of the app.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));
self.addEventListener('push', (e) => {
  let m = {};
  try { m = e.data ? e.data.json() : {}; } catch { /* not ours */ }
  e.waitUntil(self.registration.showNotification(m.title || 'Academix', { body: m.body || '', tag: m.tag || 'academix', icon: '/icon-192.png', badge: '/icon-192.png', data: { url: m.url || '/main' } }));
});
self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  const url = new URL((e.notification.data && e.notification.data.url) || '/main', self.location.origin);
  if (url.origin !== self.location.origin) return;
  e.waitUntil((async () => {
    const open = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const app = open.find((c) => new URL(c.url).pathname.startsWith('/main'));
    if (app) return app.focus();
    return self.clients.openWindow(url.href);
  })());
});
