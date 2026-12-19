// Removes the crawler-readable loading shell once Flutter renders its first frame.
(function () {
  var removed = false;
  function removeShell() {
    if (removed) return;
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
