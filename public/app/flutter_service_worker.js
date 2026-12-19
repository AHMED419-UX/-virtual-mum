// Self-cleaning replacement for legacy flutter_service_worker.js so browsers stuck on an older
// cached build clear old Flutter caches and unregister the stale worker without forcing page reloads.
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
    })()
  );
});
