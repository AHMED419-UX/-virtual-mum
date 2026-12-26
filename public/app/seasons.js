(() => {
  // ===== الإعدادات =====
  const HEMISPHERE = "north"; // "north" لمصر، و "south" لنص الكرة الجنوبي

  const SEASONS = {
    winter: { count: 90, size: [2, 6], speed: [25, 70], sway: 20, colors: ["#ffffff", "#dbeeff", "#a9d4ff"] },
    spring: { count: 70, size: [2, 6], speed: [25, 60], sway: 30, colors: ["#ffc1d9", "#ff9fc4", "#b8f2c9"] },
    summer: { count: 70, size: [2, 6], speed: [25, 60], sway: 25, colors: ["#ffd54a", "#ffb300", "#ffe89a"] },
    autumn: { count: 70, size: [2, 6], speed: [30, 75], sway: 35, colors: ["#ff9a3c", "#d9622b", "#e0a526"] }
  };

  function isValidSeason(val) {
    return !!val && Object.prototype.hasOwnProperty.call(SEASONS, val);
  }

  // ===== تحديد الموسم من التاريخ =====
  function getSeason(date = new Date()) {
    let month = date.getMonth(); // 0 = يناير
    if (HEMISPHERE === "south") month = (month + 6) % 12;
    if (month === 11 || month <= 1) return "winter"; // ديسمبر - فبراير
    if (month <= 4) return "spring";                 // مارس - مايو
    if (month <= 7) return "summer";                 // يونيو - أغسطس
    return "autumn";                                 // سبتمبر - نوفمبر
  }

  function readStoredEnabled() {
    try {
      return window.localStorage.getItem("vm_season_enabled") !== "false";
    } catch (_) {
      return true;
    }
  }

  function readStoredOverride() {
    try {
      const urlForced = new URLSearchParams(location.search).get("season");
      if (isValidSeason(urlForced)) return urlForced;
      const saved = window.localStorage.getItem("vm_season_override");
      return isValidSeason(saved) ? saved : null;
    } catch (_) {
      const urlForced = new URLSearchParams(location.search).get("season");
      return isValidSeason(urlForced) ? urlForced : null;
    }
  }

  let enabled = readStoredEnabled();
  let overrideSeason = readStoredOverride();
  let rafId = null;
  let canvas = null;
  let ctx = null;
  let particles = [];
  let w = 0;
  let h = 0;
  let activeSeason = overrideSeason || getSeason();
  let resizeBound = false;
  let listenersBound = false;

  const rand = (min, max) => Math.random() * (max - min) + min;

  function motionQuery() {
    return window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)");
  }

  function resize() {
    if (!canvas || !ctx) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    w = window.innerWidth;
    h = window.innerHeight;
    canvas.width = w * dpr;
    canvas.height = h * dpr;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }

  function populateParticles(season) {
    const cfg = SEASONS[season];
    particles = Array.from({ length: cfg.count }, () => ({
      x: rand(0, w || window.innerWidth),
      y: rand(0, h || window.innerHeight),
      size: rand(...cfg.size),
      speed: rand(...cfg.speed),
      phase: rand(0, Math.PI * 2),
      angle: rand(0, Math.PI * 2),
      spin: rand(-1.5, 1.5),
      color: cfg.colors[Math.floor(Math.random() * cfg.colors.length)]
    }));
  }

  function ensureCanvas() {
    if (canvas && document.body.contains(canvas)) return;
    const existing = document.getElementById("vm-seasonal-canvas");
    if (existing) {
      canvas = existing;
      ctx = canvas.getContext("2d");
      return;
    }
    canvas = document.createElement("canvas");
    canvas.id = "vm-seasonal-canvas";
    canvas.style.cssText =
      "position:fixed;top:0;left:0;width:100%;height:100%;pointer-events:none;z-index:9999";
    canvas.setAttribute("aria-hidden", "true");
    document.body.appendChild(canvas);
    ctx = canvas.getContext("2d");
    if (!resizeBound) {
      window.addEventListener("resize", resize);
      resizeBound = true;
    }
    resize();
  }

  function draw(p) {
    if (!ctx) return;
    ctx.save();
    ctx.translate(p.x, p.y);
    ctx.rotate(p.angle);
    ctx.fillStyle = p.color;
    ctx.beginPath();

    // كورة ناعمة شفافة شوية
    ctx.globalAlpha = 0.8;
    ctx.shadowColor = p.color;
    ctx.shadowBlur = 8;
    ctx.arc(0, 0, p.size, 0, Math.PI * 2);

    ctx.fill();
    ctx.restore();
  }

  let last = performance.now();
  function animate(now) {
    const mq = motionQuery();
    if (!enabled || document.hidden || (mq && mq.matches) || !ctx) {
      rafId = null;
      return;
    }
    const cfg = SEASONS[activeSeason];
    const dt = Math.min((now - last) / 1000, 0.05);
    last = now;
    ctx.clearRect(0, 0, w, h);

    for (const p of particles) {
      p.phase += dt;
      p.angle += p.spin * dt;
      p.y += p.speed * dt;
      p.x += Math.sin(p.phase) * cfg.sway * dt;

      // لما تخرج من الشاشة ترجع من الناحية التانية
      if (p.y > h + 15) { p.y = -15; p.x = rand(0, w); }
      if (p.y < -15)    { p.y = h + 15; p.x = rand(0, w); }
      if (p.x > w + 15) p.x = -15;
      if (p.x < -15)    p.x = w + 15;

      draw(p);
    }
    rafId = requestAnimationFrame(animate);
  }

  function stopLoop() {
    if (rafId !== null) {
      cancelAnimationFrame(rafId);
      rafId = null;
    }
    if (ctx && w > 0 && h > 0) {
      ctx.clearRect(0, 0, w, h);
    }
  }

  function syncRuntime() {
    activeSeason = overrideSeason || getSeason();
    const mq = motionQuery();
    if (!enabled || (mq && mq.matches)) {
      stopLoop();
      if (canvas) canvas.dataset.season = activeSeason;
      return;
    }
    if (!document.body) return;
    ensureCanvas();
    if (!canvas || !ctx) return;
    canvas.dataset.season = activeSeason;
    resize();
    if (!particles.length) {
      populateParticles(activeSeason);
    }
    if (rafId === null && !document.hidden) {
      last = performance.now();
      rafId = requestAnimationFrame(animate);
    }
  }

  function start() {
    if (!listenersBound) {
      listenersBound = true;
      document.addEventListener("visibilitychange", syncRuntime);
      const mq = motionQuery();
      if (mq && typeof mq.addEventListener === "function") {
        mq.addEventListener("change", syncRuntime);
      }
    }
    syncRuntime();
  }

  // ===== واجهة تحكم من التطبيق =====
  function getStateObj() {
    const mq = motionQuery();
    return {
      enabled: enabled,
      season: overrideSeason || getSeason(),
      override: overrideSeason,
      reducedMotion: !!(mq && mq.matches),
    };
  }

  window.vmSeasonGetStateJson = function () {
    return JSON.stringify(getStateObj());
  };

  window.vmSeasonSetEnabled = function (nextEnabled) {
    enabled = !!nextEnabled;
    try {
      window.localStorage.setItem("vm_season_enabled", enabled ? "true" : "false");
    } catch (_) {}
    syncRuntime();
    return window.vmSeasonGetStateJson();
  };

  window.vmSeasonSetOverride = function (nextSeason) {
    overrideSeason = isValidSeason(nextSeason) ? nextSeason : null;
    try {
      if (overrideSeason) {
        window.localStorage.setItem("vm_season_override", overrideSeason);
      } else {
        window.localStorage.removeItem("vm_season_override");
      }
    } catch (_) {}
    activeSeason = overrideSeason || getSeason();
    populateParticles(activeSeason);
    syncRuntime();
    return window.vmSeasonGetStateJson();
  };

  window.vmSeasonControl = {
    getState: getStateObj,
    setEnabled: window.vmSeasonSetEnabled,
    setSeason: window.vmSeasonSetOverride,
  };

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start);
  } else {
    start();
  }
})();
