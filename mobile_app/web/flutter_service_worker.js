// Self-cleaning replacement for legacy flutter_service_worker.js so browsers stuck on an older
// cached build immediately clear old Flutter caches, unregister the stale worker, and reload fresh assets.
self.addEventListener('install', function () {
  self.skipWaiting();
});

self.addEventListener('activate', function (event) {
  event.waitUntil(
    (async function () {
      try {
        var keys = await caches.keys();
        await Promise.all(
          keys.map(function (k) {
            return caches.delete(k);
          })
        );
      } catch (_) {}
      try {
        await self.registration.unregister();
      } catch (_) {}
      try {
        var allClients = await self.clients.matchAll({
          type: 'window',
          includeUncontrolled: true,
        });
        for (var i = 0; i < allClients.length; i++) {
          allClients[i].navigate(allClients[i].url);
        }
      } catch (_) {}
    })()
  );
});
