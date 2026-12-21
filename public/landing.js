// Progressive Editorial Motion, Scroll Progress, Feature TOC Spy, Theme Switch, and Anonymous Funnel Analytics.
(function () {
  var search = window.location.search || '';
  if (search.indexOf('google_token=') !== -1 || search.indexOf('auth_error=') !== -1) {
    window.location.replace('/app/' + search + (window.location.hash || ''));
    return;
  }

  var loadStartedAt = performance.now ? performance.now() : Date.now();
  var reducedMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var finePointer = window.matchMedia && window.matchMedia('(hover: hover) and (pointer: fine)').matches;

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
        navigator.sendBeacon('/analytics/event', new Blob([payload], { type: 'application/json' }));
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
      return window.localStorage.getItem('vm_public_theme') === 'light' ? 'light' : 'dark';
    } catch (_) {
      return 'dark';
    }
  }

  function applyTheme(mode) {
    var root = document.documentElement;
    if (mode === 'light') root.setAttribute('data-theme', 'light');
    else root.removeAttribute('data-theme');
    var btn = document.getElementById('vmThemeToggle');
    if (btn) {
      btn.setAttribute('aria-pressed', mode === 'light' ? 'true' : 'false');
      btn.textContent = mode === 'light' ? '🌙 داكن' : '☀️ ورقي';
    }
  }

  applyTheme(getStoredTheme());

  if (!reducedMotion) {
    document.documentElement.classList.add('vm-anim-ready');
  }

  document.addEventListener('DOMContentLoaded', function () {
    applyTheme(getStoredTheme());

    // Telemetry for landing readiness & CTA clicks
    var readyMs = (performance.now ? performance.now() : Date.now()) - loadStartedAt;
    if (window.location.pathname === '/' || window.location.pathname === '/index.html') {
      trackEvent('landing_view', 'page', readyMs);
      trackEvent('cta_ready', 'hero', readyMs);
    }

    var toggle = document.getElementById('vmThemeToggle');
    if (toggle) {
      toggle.addEventListener('click', function () {
        var next = document.documentElement.getAttribute('data-theme') === 'light' ? 'dark' : 'light';
        try { window.localStorage.setItem('vm_public_theme', next); } catch (_) {}
        applyTheme(next);
      });
    }

    var ctas = document.querySelectorAll('[data-cta-placement]');
    for (var c = 0; c < ctas.length; c++) {
      ctas[c].addEventListener('click', function () {
        var elapsed = (performance.now ? performance.now() : Date.now()) - loadStartedAt;
        trackEvent('cta_click', this.getAttribute('data-cta-placement') || 'unknown', elapsed);
      });
    }

    // 1. Hairline scroll progress bar (transform scaleX via rAF)
    var progressBar = document.getElementById('vmScrollProgress');
    if (progressBar && !reducedMotion) {
      var scrollTicking = false;
      function updateScrollBar() {
        scrollTicking = false;
        var docH = document.documentElement.scrollHeight - window.innerHeight;
        var ratio = docH > 0 ? Math.min(1, Math.max(0, window.scrollY / docH)) : 0;
        progressBar.style.transform = 'scaleX(' + ratio.toFixed(4) + ')';
      }
      window.addEventListener('scroll', function () {
        if (!scrollTicking) {
          scrollTicking = true;
          requestAnimationFrame(updateScrollBar);
        }
      }, { passive: true });
      updateScrollBar();
    }

    // 2. Spotlight radial cursor glow on desktop pointer devices via rAF
    if (finePointer && !reducedMotion) {
      var cards = document.querySelectorAll('.vm-card');
      for (var m = 0; m < cards.length; m++) {
        (function (card) {
          var rafPending = false;
          var lastX = 0, lastY = 0;
          card.addEventListener('pointermove', function (e) {
            var rect = card.getBoundingClientRect();
            lastX = e.clientX - rect.left;
            lastY = e.clientY - rect.top;
            if (!rafPending) {
              rafPending = true;
              requestAnimationFrame(function () {
                rafPending = false;
                card.style.setProperty('--mx', lastX + 'px');
                card.style.setProperty('--my', lastY + 'px');
              });
            }
          });
        })(cards[m]);
      }
    }

    // 3. Once-only IntersectionObserver section/card reveal (only below fold, fallback-safe!)
    var revealEls = document.querySelectorAll('[data-reveal]');
    if (!reducedMotion && 'IntersectionObserver' in window && revealEls.length) {
      var vh = window.innerHeight || 900;
      var toObserve = [];
      for (var r = 0; r < revealEls.length; r++) {
        var el = revealEls[r];
        var rect = el.getBoundingClientRect();
        if (rect.top > vh * 0.92) {
          el.classList.add('vm-reveal-pending');
          var delayIdx = parseInt(el.getAttribute('data-stagger') || '0', 10);
          el.style.transitionDelay = (delayIdx * 80) + 'ms';
          toObserve.push(el);
        }
      }
      if (toObserve.length) {
        var revealObs = new IntersectionObserver(function (entries, obs) {
          for (var i = 0; i < entries.length; i++) {
            if (entries[i].isIntersecting) {
              var target = entries[i].target;
              target.classList.remove('vm-reveal-pending');
              target.classList.add('vm-revealed');
              obs.unobserve(target);
            }
          }
        }, { threshold: 0.12, rootMargin: '0px 0px -24px 0px' });
        for (var o = 0; o < toObserve.length; o++) {
          revealObs.observe(toObserve[o]);
        }
      }
    }

    // 4. Focus ring draw-on-scroll (once)
    var ringWrap = document.querySelector('[data-ring-draw]');
    if (ringWrap && !reducedMotion && 'IntersectionObserver' in window) {
      ringWrap.classList.add('vm-ring-pending');
      var ringObs = new IntersectionObserver(function (entries, obs) {
        if (entries[0] && entries[0].isIntersecting) {
          ringWrap.classList.remove('vm-ring-pending');
          obs.unobserve(ringWrap);
        }
      }, { threshold: 0.3 });
      ringObs.observe(ringWrap);
    }

    // 5. Proof sequential walkthrough ("رسالة -> كتابة -> خطوة -> تركيز")
    var proofSeq = document.querySelector('[data-chat-seq]');
    if (proofSeq) {
      var stages = proofSeq.querySelectorAll('[data-seq-stage]');
      var seqPlayed = false;
      function playProofSeq() {
        if (reducedMotion) return;
        for (var s = 0; s < stages.length; s++) {
          stages[s].classList.add('is-muted');
          stages[s].classList.remove('is-highlighted');
        }
        [0, 1, 2].forEach(function (idx, stepNum) {
          setTimeout(function () {
            if (!stages[idx]) return;
            stages[idx].classList.remove('is-muted');
            stages[idx].classList.add('is-highlighted');
          }, stepNum * 280);
        });
      }
      if (!reducedMotion && 'IntersectionObserver' in window) {
        var seqObs = new IntersectionObserver(function (entries, obs) {
          if (entries[0] && entries[0].isIntersecting && !seqPlayed) {
            seqPlayed = true;
            playProofSeq();
            obs.unobserve(proofSeq);
          }
        }, { threshold: 0.25 });
        seqObs.observe(proofSeq);
      }
      var replayBtn = document.getElementById('vmReplayProof');
      if (replayBtn) {
        replayBtn.addEventListener('click', playProofSeq);
      }
    }

    // 6. Sticky TOC active spy on /features
    var tocLinks = document.querySelectorAll('[data-toc-link]');
    var tocSections = document.querySelectorAll('[data-toc-section]');
    if (tocLinks.length && tocSections.length && 'IntersectionObserver' in window) {
      function setActiveToc(id) {
        for (var t = 0; t < tocLinks.length; t++) {
          var isMatch = tocLinks[t].getAttribute('href') === '#' + id;
          tocLinks[t].classList.toggle('is-active', isMatch);
          if (isMatch) {
            tocLinks[t].setAttribute('aria-current', 'true');
            if (tocLinks[t].scrollIntoView && window.innerWidth <= 960) {
              try { tocLinks[t].scrollIntoView({ behavior: reducedMotion ? 'auto' : 'smooth', inline: 'center', block: 'nearest' }); } catch (_) {}
            }
          } else {
            tocLinks[t].removeAttribute('aria-current');
          }
        }
      }
      var tocObs = new IntersectionObserver(function (entries) {
        for (var e = 0; e < entries.length; e++) {
          if (entries[e].isIntersecting) {
            setActiveToc(entries[e].target.id);
            break;
          }
        }
      }, { rootMargin: '-20% 0px -65% 0px', threshold: 0.05 });
      for (var sc = 0; sc < tocSections.length; sc++) {
        tocObs.observe(tocSections[sc]);
      }
    }
  });
})();
