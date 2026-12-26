(() => {
  // ===== الإعدادات =====
  const HEMISPHERE = "north"; // "north" لمصر، و "south" لنص الكرة الجنوبي

  const SEASONS = {
    winter: { count: 120, size: [2, 5],  speed: [30, 80],   sway: 20, colors: ["#ffffff", "#dbeeff", "#a9d4ff"] },
    spring: { count: 45,  size: [5, 9],  speed: [30, 60],   sway: 45, colors: ["#ffc1d9", "#ff9fc4", "#ffe0ec"] },
    summer: { count: 50,  size: [2, 4],  speed: [-30, -10], sway: 25, colors: ["#ffd54a", "#ffb300", "#ffe89a"] },
    autumn: { count: 35,  size: [7, 12], speed: [40, 90],   sway: 55, colors: ["#d9822b", "#b5451f", "#e0a526"] }
  };

  // ===== تحديد الموسم من التاريخ =====
  function getSeason(date = new Date()) {
    let month = date.getMonth(); // 0 = يناير
    if (HEMISPHERE === "south") month = (month + 6) % 12;
    if (month === 11 || month <= 1) return "winter"; // ديسمبر - فبراير
    if (month <= 4) return "spring";                 // مارس - مايو
    if (month <= 7) return "summer";                 // يونيو - أغسطس
    return "autumn";                                 // سبتمبر - نوفمبر
  }

  function start() {
    // احترام إعداد تقليل الحركة في الجهاز
    const motionQuery = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)");
    if (motionQuery && motionQuery.matches) return;
    if (document.getElementById("vm-seasonal-canvas")) return;

    // للتجربة: ضيف ?season=summer في آخر اللينك
    const forced = new URLSearchParams(location.search).get("season");
    const season = forced && Object.prototype.hasOwnProperty.call(SEASONS, forced) ? forced : getSeason();
    const cfg = SEASONS[season];

    const canvas = document.createElement("canvas");
    canvas.id = "vm-seasonal-canvas";
    canvas.dataset.season = season;
    canvas.style.cssText =
      "position:fixed;top:0;left:0;width:100%;height:100%;pointer-events:none;z-index:9999";
    canvas.setAttribute("aria-hidden", "true");
    document.body.appendChild(canvas);
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    let w = 0;
    let h = 0;
    function resize() {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      w = window.innerWidth;
      h = window.innerHeight;
      canvas.width = w * dpr;
      canvas.height = h * dpr;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    }
    window.addEventListener("resize", resize);
    resize();

    const rand = (min, max) => Math.random() * (max - min) + min;

    const particles = Array.from({ length: cfg.count }, () => ({
      x: rand(0, w),
      y: rand(0, h),
      size: rand(...cfg.size),
      speed: rand(...cfg.speed),
      phase: rand(0, Math.PI * 2),
      angle: rand(0, Math.PI * 2),
      spin: rand(-1.5, 1.5),
      color: cfg.colors[Math.floor(Math.random() * cfg.colors.length)]
    }));

    function draw(p) {
      ctx.save();
      ctx.translate(p.x, p.y);
      ctx.rotate(p.angle);
      ctx.fillStyle = p.color;
      ctx.beginPath();

      if (season === "winter") {          // تلج
        ctx.globalAlpha = 0.85;
        ctx.shadowColor = "#7fb8ff";
        ctx.shadowBlur = 4;
        ctx.arc(0, 0, p.size, 0, Math.PI * 2);
      } else if (season === "spring") {   // ورق ورد
        ctx.ellipse(0, 0, p.size, p.size * 0.55, 0, 0, Math.PI * 2);
      } else if (season === "summer") {   // نقط نور طالعة لفوق
        ctx.globalAlpha = 0.5 + 0.4 * Math.sin(p.phase * 2);
        ctx.shadowColor = p.color;
        ctx.shadowBlur = 12;
        ctx.arc(0, 0, p.size, 0, Math.PI * 2);
      } else {                            // ورق شجر
        ctx.moveTo(0, -p.size);
        ctx.quadraticCurveTo(p.size, 0, 0, p.size);
        ctx.quadraticCurveTo(-p.size, 0, 0, -p.size);
      }

      ctx.fill();
      ctx.restore();
    }

    let rafId = null;
    let last = performance.now();

    function animate(now) {
      if (document.hidden || (motionQuery && motionQuery.matches)) {
        rafId = null;
        return;
      }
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

    function onVisibilityOrMotionChange() {
      if (document.hidden || (motionQuery && motionQuery.matches)) {
        if (rafId !== null) {
          cancelAnimationFrame(rafId);
          rafId = null;
        }
        if (motionQuery && motionQuery.matches) {
          ctx.clearRect(0, 0, w, h);
        }
      } else if (rafId === null) {
        last = performance.now();
        rafId = requestAnimationFrame(animate);
      }
    }

    document.addEventListener("visibilitychange", onVisibilityOrMotionChange);
    if (motionQuery && typeof motionQuery.addEventListener === "function") {
      motionQuery.addEventListener("change", onVisibilityOrMotionChange);
    }

    rafId = requestAnimationFrame(animate);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start);
  } else {
    start();
  }
})();
