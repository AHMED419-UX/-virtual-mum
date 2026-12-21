// Progressive enhancement: OAuth forwarder, theme sync, scenario toggle, and privacy-safe CTA funnel analytics.
(function () {
  var search = window.location.search || '';
  if (search.indexOf('google_token=') !== -1 || search.indexOf('auth_error=') !== -1) {
    window.location.replace('/app/' + search + (window.location.hash || ''));
    return;
  }

  var loadStartedAt = performance.now ? performance.now() : Date.now();
  var firstActionSent = false;

  function getVisitorId() {
    try {
      var id = window.sessionStorage.getItem('vm_visitor_id');
      if (!id) {
        id = (window.crypto && crypto.randomUUID)
          ? crypto.randomUUID()
          : 'v_' + Math.random().toString(36).slice(2) + Date.now();
        window.sessionStorage.setItem('vm_visitor_id', id);
      }
      return id;
    } catch (_) {
      return 'anon';
    }
  }

  function trackEvent(eventName, placement, elapsedMs) {
    try {
      var payload = JSON.stringify({
        event_name: eventName,
        placement: placement || null,
        visitor_id: getVisitorId(),
        time_to_click_ms: typeof elapsedMs === 'number' ? Math.max(0, Math.round(elapsedMs)) : null,
        path: window.location.pathname || '/',
      });
      if (navigator.sendBeacon) {
        var blob = new Blob([payload], { type: 'application/json' });
        navigator.sendBeacon('/analytics/event', blob);
      } else {
        fetch('/analytics/event', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: payload,
          keepalive: true,
        }).catch(function () {});
      }
    } catch (_) {}
  }

  function getStoredTheme() {
    try {
      var raw = window.localStorage.getItem('flutter.vm_theme_mode');
      return raw && raw.replace(/"/g, '') === 'dark' ? 'dark' : 'light';
    } catch (_) {
      return 'light';
    }
  }

  function applyTheme(mode) {
    var root = document.documentElement;
    if (mode === 'dark') root.setAttribute('data-theme', 'dark');
    else root.removeAttribute('data-theme');
    var btn = document.getElementById('vmThemeToggle');
    if (btn) {
      btn.setAttribute('aria-pressed', mode === 'dark' ? 'true' : 'false');
      btn.textContent = mode === 'dark' ? '☀️ نهاري' : '🌙 ليلي';
    }
  }

  applyTheme(getStoredTheme());

  var SCENARIOS = {
    study: {
      chat: '«محتاج أخلص تلخيص الفصل ومش قادر أبدأ»',
      step: '«افتح الكتاب واقرأ عناوين أول 3 صفحات فقط لمدة 5 دقايق، من غير ما تكتب ملخص كامل.»',
      reminder: 'مراجعة عناوين الفيزياء • اليوم 6:00 م',
    },
    work: {
      chat: '«عندي 5 مهام شغل متراكمة ومش عارف أرتب أولويتي»',
      step: '«اختار مهمة واحدة تاخد 10 دقايق بس دلوقتي، وأجّل الباقي لخطة بكرة من غير ضغط.»',
      reminder: 'إنهاء مسودة التقرير • اليوم 8:00 م',
    },
  };

  document.addEventListener('DOMContentLoaded', function () {
    applyTheme(getStoredTheme());

    var readyMs = (performance.now ? performance.now() : Date.now()) - loadStartedAt;
    if (window.location.pathname === '/' || window.location.pathname === '/index.html') {
      trackEvent('landing_view', 'page', readyMs);
      trackEvent('cta_ready', 'hero', readyMs);
    }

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

    // Track exact CTA clicks by placement (`header`, `hero`, `final_cta`) + time-to-first-click
    var ctas = document.querySelectorAll('[data-cta-placement]');
    for (var i = 0; i < ctas.length; i++) {
      ctas[i].addEventListener('click', function () {
        var elapsed = (performance.now ? performance.now() : Date.now()) - loadStartedAt;
        var placement = this.getAttribute('data-cta-placement') || 'unknown';
        if (!firstActionSent) {
          firstActionSent = true;
        }
        trackEvent('cta_click', placement, elapsed);
      });
    }

    // Scenario switcher in Section 2
    var scenarioBtns = document.querySelectorAll('[data-scenario]');
    var chatEl = document.getElementById('demoChat');
    var stepEl = document.getElementById('demoStep');
    var remEl = document.getElementById('demoReminder');
    for (var j = 0; j < scenarioBtns.length; j++) {
      scenarioBtns[j].addEventListener('click', function () {
        var key = this.getAttribute('data-scenario');
        var item = SCENARIOS[key];
        if (!item) return;
        for (var k = 0; k < scenarioBtns.length; k++) {
          var active = scenarioBtns[k] === this;
          scenarioBtns[k].classList.toggle('is-active', active);
          scenarioBtns[k].setAttribute('aria-selected', active ? 'true' : 'false');
        }
        if (chatEl) chatEl.textContent = item.chat;
        if (stepEl) stepEl.textContent = item.step;
        if (remEl) remEl.textContent = item.reminder;
      });
    }
  });
})();
