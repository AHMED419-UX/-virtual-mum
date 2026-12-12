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

  function isIosNonStandalone() {
    var ua = navigator.userAgent || '';
    var isIos = /iPad|iPhone|iPod/.test(ua);
    var standalone = window.matchMedia && window.matchMedia('(display-mode: standalone)').matches;
    return isIos && !standalone && !navigator.standalone;
  }

  async function ensurePushRegistration() {
    var regs = await navigator.serviceWorker.getRegistrations();
    for (var i = 0; i < regs.length; i++) {
      var u =
        (regs[i].active && regs[i].active.scriptURL) ||
        (regs[i].waiting && regs[i].waiting.scriptURL) ||
        (regs[i].installing && regs[i].installing.scriptURL) ||
        '';
      if (u.indexOf('flutter_service_worker.js') !== -1) {
        try {
          await regs[i].unregister();
        } catch (_) {}
      }
    }
    var reg = await navigator.serviceWorker.register('/push-sw.js', { scope: '/' });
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
        setTimeout(finish, 3000);
      });
    }
    if (!reg.active && navigator.serviceWorker.ready) {
      try {
        reg = await Promise.race([
          navigator.serviceWorker.ready,
          new Promise(function (r) { setTimeout(function () { r(reg); }, 2000); }),
        ]);
      } catch (_) {}
    }
    return reg;
  }

  window.vmGetPushStatus = async function () {
    try {
      if (isIosNonStandalone()) {
        return JSON.stringify({ supported: false, permission: 'ios_homescreen', subscribed: false });
      }
      if (!('Notification' in window) || !('serviceWorker' in navigator) || !('PushManager' in window)) {
        return JSON.stringify({ supported: false, permission: 'unsupported', subscribed: false });
      }
      var reg = await navigator.serviceWorker.getRegistration('/');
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

  // Call synchronously on user tap BEFORE awaiting any backend fetch so mobile browsers never drop user gesture.
  window.vmRequestNotificationPermission = async function () {
    try {
      if (isIosNonStandalone()) return 'ios_homescreen';
      if (!('Notification' in window) || !('serviceWorker' in navigator) || !('PushManager' in window)) {
        return 'unsupported';
      }
      if (Notification.permission === 'granted') return 'granted';
      if (Notification.permission === 'denied') return 'denied';
      var res = await Notification.requestPermission();
      return res || Notification.permission || 'default';
    } catch (e) {
      return 'error:' + String(e);
    }
  };

  window.vmSubscribeWebPush = async function (vapidPublicKey) {
    try {
      if (isIosNonStandalone()) {
        return JSON.stringify({ ok: false, reason: 'ios_homescreen' });
      }
      if (!('Notification' in window) || !('serviceWorker' in navigator) || !('PushManager' in window)) {
        return JSON.stringify({ ok: false, reason: 'unsupported' });
      }
      // Request permission BEFORE any async network or SW step to keep transient user activation alive.
      var permission = Notification.permission;
      if (permission === 'default') {
        permission = await Notification.requestPermission();
      }
      if (permission !== 'granted') {
        return JSON.stringify({ ok: false, reason: permission || 'denied' });
      }
      if (!vapidPublicKey) {
        return JSON.stringify({ ok: false, reason: 'missing_vapid_key' });
      }

      var reg = await ensurePushRegistration();
      var appServerKey = urlBase64ToUint8Array(vapidPublicKey);
      var subscription = await reg.pushManager.getSubscription();
      if (!subscription) {
        try {
          subscription = await reg.pushManager.subscribe({
            userVisibleOnly: true,
            applicationServerKey: appServerKey,
          });
        } catch (subErr) {
          var existing = await reg.pushManager.getSubscription();
          if (existing) {
            await existing.unsubscribe();
            subscription = await reg.pushManager.subscribe({
              userVisibleOnly: true,
              applicationServerKey: appServerKey,
            });
          } else {
            throw subErr;
          }
        }
      }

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
