/* Forest Explorer moved to /forest-explorer/. This worker replaces the old one in browsers that were here before: it removes itself and
   opens the pages again, which then redirect. Caches of other folders are left alone. */
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil((async () => {
  await self.registration.unregister();
  for (const c of await self.clients.matchAll({ type: 'window', includeUncontrolled: true })) if (c.url.startsWith(self.registration.scope)) c.navigate(c.url).catch(() => {});
})()));
