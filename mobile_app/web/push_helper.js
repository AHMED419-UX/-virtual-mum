(function() {
  function urlBase64ToUint8Array(base64String) {
    var padding = '='.repeat((4 - (base64String.length % 4)) % 4);
    var base64 = (base64String + padding).replace(/-/g, '+').replace(/_/g, '/');
    var rawData = window.atob(base64);
    var outputArray = new Uint8Array(rawData.length);
    for (var i = 0; i < rawData.length; ++i) {
      outputArray[i] = rawData.charCodeAt(i);
    }
    return outputArray;
  }

  function waitForActivated(reg) {
    return new Promise(function(resolve, reject) {
      if (reg.active) {
        resolve(reg);
        return;
      }
      var worker = reg.installing || reg.waiting;
      if (!worker) {
        resolve(reg);
        return;
      }
      worker.addEventListener('statechange', function() {
        if (worker.state === 'activated') resolve(reg);
        else if (worker.state === 'redundant') reject(new Error('Service Worker redundant'));
      });
    });
  }

  window.vmSubscribeWebPush = async function(vapidPublicKey) {
    try {
      if (!('serviceWorker' in navigator) || !('PushManager' in window) || !('Notification' in window)) {
        return JSON.stringify({ ok: false, reason: 'unsupported' });
      }
      var perm = Notification.permission;
      if (perm === 'default') {
        perm = await Notification.requestPermission();
      }
      if (perm !== 'granted') {
        return JSON.stringify({ ok: false, reason: 'denied' });
      }
      var reg = await navigator.serviceWorker.register('/push-sw.js', { scope: '/push/' });
      await waitForActivated(reg);
      var sub = await reg.pushManager.getSubscription();
      if (!sub) {
        sub = await reg.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: urlBase64ToUint8Array(vapidPublicKey)
        });
      }
      var json = sub.toJSON();
      return JSON.stringify({
        ok: true,
        endpoint: json.endpoint,
        p256dh: json.keys && json.keys.p256dh,
        auth: json.keys && json.keys.auth,
        userAgent: navigator.userAgent || ''
      });
    } catch (e) {
      return JSON.stringify({ ok: false, reason: e && e.message ? e.message : String(e) });
    }
  };
})();
