// Progressive enhancement for SEO static pages (theme sync, OAuth redirect forwarding, returning CTA label).
(function () {
  // 1. Forward legacy OAuth query redirects straight into /app/ so auth callbacks never break.
  var search = window.location.search || '';
  if (search.indexOf('google_token=') !== -1 || search.indexOf('auth_error=') !== -1) {
    window.location.replace('/app/' + search + (window.location.hash || ''));
    return;
  }

  // 2. Sync Light/Dark mode preference with Flutter SharedPreferences (`flutter.vm_theme_mode`).
  function getStoredTheme() {
    try {
      var raw = window.localStorage.getItem('flutter.vm_theme_mode');
      if (!raw) return 'light';
      return raw.replace(/"/g, '') === 'dark' ? 'dark' : 'light';
    } catch (_) {
      return 'light';
    }
  }

  function applyTheme(mode) {
    var root = document.documentElement;
    if (mode === 'dark') {
      root.setAttribute('data-theme', 'dark');
    } else {
      root.removeAttribute('data-theme');
    }
    var btn = document.getElementById('vmThemeToggle');
    if (btn) {
      btn.setAttribute('aria-pressed', mode === 'dark' ? 'true' : 'false');
      btn.textContent = mode === 'dark' ? '☀️ نهاري' : '🌙 ليلي';
    }
  }

  applyTheme(getStoredTheme());

  document.addEventListener('DOMContentLoaded', function () {
    applyTheme(getStoredTheme());

    var toggle = document.getElementById('vmThemeToggle');
    if (toggle) {
      toggle.addEventListener('click', function () {
        var next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
        try {
          window.localStorage.setItem('flutter.vm_theme_mode', JSON.stringify(next));
        } catch (_) {}
        applyTheme(next);
      });
    }

    // 3. Personalize CTA copy for returning visitors without blocking or redirecting crawlers.
    try {
      var hasSession = !!window.localStorage.getItem('flutter.user_id');
      if (hasSession) {
        var ctas = document.querySelectorAll('[data-returning-label]');
        for (var i = 0; i < ctas.length; i++) {
          ctas[i].textContent = ctas[i].getAttribute('data-returning-label');
        }
      }
    } catch (_) {}
  });
})();
