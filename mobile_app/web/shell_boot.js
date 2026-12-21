// Removes the loading shell once Flutter renders its first frame and logs anonymous app boot readiness.
(function () {
  var removed = false;
  var bootStart = performance.now ? performance.now() : Date.now();

  function trackAppLoaded() {
    try {
      var vid = null;
      try { vid = window.sessionStorage.getItem('vm_visitor_id'); } catch (_) {}
      var payload = JSON.stringify({
        event_name: 'app_loaded',
        placement: 'app',
        visitor_id: vid,
        time_to_click_ms: Math.max(0, Math.round((performance.now ? performance.now() : Date.now()) - bootStart)),
        path: window.location.pathname || '/app/',
      });
      if (navigator.sendBeacon) {
        navigator.sendBeacon('/analytics/event', new Blob([payload], { type: 'application/json' }));
      }
    } catch (_) {}
  }

  function removeShell() {
    if (removed) return;
    trackAppLoaded();
    var shell = document.getElementById('vm-shell');
    if (!shell) {
      removed = true;
      return;
    }
    removed = true;
    requestAnimationFrame(function () {
      if (shell.parentNode) {
        shell.parentNode.removeChild(shell);
      }
    });
  }

  window.addEventListener('flutter-first-frame', removeShell, { once: true });

  if ('MutationObserver' in window) {
    var obs = new MutationObserver(function () {
      var fv = document.querySelector('flutter-view, flt-glass-pane');
      if (fv && fv.getBoundingClientRect().height > 100) {
        obs.disconnect();
        removeShell();
      }
    });
    if (document.body) {
      obs.observe(document.body, { childList: true, subtree: true });
    }
  }
})();
