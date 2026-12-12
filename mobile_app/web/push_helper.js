// Web Push subscription helper for Virtual Mum (uses VAPID public key from backend)
(function () {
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

  function arrayBufferToBase64Url(buf) {
    var bytes = new Uint8Array(buf);
    var binary = '';
    for (var i = 0; i < bytes.byteLength; i++) {
      binary += String.fromCharCode(bytes[i]);
    }
    return window.btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  async function ensurePushRegistration() {
    var reg = await navigator.serviceWorker.register('/push-sw.js', { scope: '/push/' });
    if (reg.active) return reg;
    var sw = reg.installing || reg.waiting;
    if (sw) {
      await new Promise(function (resolve) {
        var done = false;
        function finish() {
          if (!done) {
            done = true;
            resolve();
          }
        }
        sw.addEventListener('statechange', function () {
          if (sw.state === 'activated' || sw.state === 'redundant') finish();
        });
        setTimeout(finish, 2500);
      });
    }
    return reg;
  }

  window.vmGetPushStatus = async function () {
    try {
      if (!('Notification' in window) || !('serviceWorker' in navigator) || !('PushManager' in window)) {
        return JSON.stringify({ supported: false, permission: 'unsupported', subscribed: false });
      }
      var reg = await navigator.serviceWorker.getRegistration('/push/');
      var sub = reg ? await reg.pushManager.getSubscription() : null;
      return JSON.stringify({
        supported: true,
        permission: Notification.permission,
        subscribed: !!sub,
        endpoint: sub ? sub.endpoint : null,
      });
    } catch (e) {
      return JSON.stringify({ supported: false, permission: 'error', subscribed: false, reason: String(e) });
    }
  };

  window.vmSubscribeWebPush = async function (vapidPublicKey) {
    try {
      if (!('Notification' in window) || !('serviceWorker' in navigator) || !('PushManager' in window)) {
        return JSON.stringify({ ok: false, reason: 'unsupported' });
      }
      var permission = Notification.permission;
      if (permission === 'default') {
        permission = await Notification.requestPermission();
      }
      if (permission !== 'granted') {
        return JSON.stringify({ ok: false, reason: permission || 'denied' });
      }

      var reg = await ensurePushRegistration();
      var existing = await reg.pushManager.getSubscription();
      var subscription = existing || await reg.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: urlBase64ToUint8Array(vapidPublicKey),
      });

      var p256dh = subscription.getKey('p256dh');
      var auth = subscription.getKey('auth');
      if (!p256dh || !auth) {
        return JSON.stringify({ ok: false, reason: 'missing_keys' });
      }
      return JSON.stringify({
        ok: true,
        endpoint: subscription.endpoint,
        p256dh: arrayBufferToBase64Url(p256dh),
        auth: arrayBufferToBase64Url(auth),
        userAgent: navigator.userAgent || '',
      });
    } catch (e) {
      return JSON.stringify({ ok: false, reason: String(e) });
    }
  };
})();
