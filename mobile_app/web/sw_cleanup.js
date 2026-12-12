// Evicts any legacy caching flutter_service_worker.js or old /push/ sub-scope registration cleanly
// on startup so returning users never get stuck on an outdated cached build.
(function () {
  if (!('serviceWorker' in navigator)) return;
  navigator.serviceWorker
    .getRegistrations()
    .then(async function (regs) {
      var hadStale = false;
      for (var i = 0; i < regs.length; i++) {
        var reg = regs[i];
        var url =
          (reg.active && reg.active.scriptURL) ||
          (reg.waiting && reg.waiting.scriptURL) ||
          (reg.installing && reg.installing.scriptURL) ||
          '';
        if (
          url.indexOf('flutter_service_worker.js') !== -1 ||
          (reg.scope && reg.scope.indexOf('/push/') !== -1)
        ) {
          try {
            await reg.unregister();
            hadStale = true;
          } catch (_) {}
        }
      }
      if (hadStale && 'caches' in window) {
        try {
          var keys = await caches.keys();
          await Promise.all(
            keys.map(function (k) {
              return caches.delete(k);
            })
          );
        } catch (_) {}
      }
      if (hadStale && !sessionStorage.getItem('vm_sw_evicted_v1')) {
        sessionStorage.setItem('vm_sw_evicted_v1', '1');
        window.location.reload();
      }
    })
    .catch(function () {});
})();
