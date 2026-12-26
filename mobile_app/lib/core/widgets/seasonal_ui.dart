import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/seasonal_helper.dart';

enum VirtualMumSeason { winter, spring, summer, autumn }

VirtualMumSeason seasonFromDate(DateTime date) {
  final m = date.month;
  if (m == 12 || m <= 2) return VirtualMumSeason.winter;
  if (m <= 5) return VirtualMumSeason.spring;
  if (m <= 8) return VirtualMumSeason.summer;
  return VirtualMumSeason.autumn;
}

VirtualMumSeason? parseSeasonOrNull(String? raw) {
  switch (raw) {
    case 'winter':
      return VirtualMumSeason.winter;
    case 'spring':
      return VirtualMumSeason.spring;
    case 'summer':
      return VirtualMumSeason.summer;
    case 'autumn':
      return VirtualMumSeason.autumn;
    default:
      return null;
  }
}

/// Shared seasonal ambiance state synchronized with Web canvas `seasons.js` when running on Web.
class SeasonalController extends ChangeNotifier {
  static final SeasonalController instance = SeasonalController._();

  bool _enabled = true;
  VirtualMumSeason? _override;
  bool _syncedOnce = false;

  SeasonalController._();

  bool get enabled => _enabled;
  VirtualMumSeason? get override => _override;
  VirtualMumSeason get effectiveSeason => _override ?? seasonFromDate(DateTime.now());

  void syncFromPlatform() {
    if (_syncedOnce) return;
    _syncedOnce = true;
    final raw = seasonalGetStateJson();
    if (raw != null && raw.isNotEmpty) {
      _applyJsonState(raw, notify: false);
    }
  }

  void _applyJsonState(String raw, {bool notify = true}) {
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        final nextEnabled = map['enabled'] as bool? ?? true;
        final nextOverride = parseSeasonOrNull(map['override'] as String?);
        final changed = nextEnabled != _enabled || nextOverride != _override;
        _enabled = nextEnabled;
        _override = nextOverride;
        if (changed && notify) notifyListeners();
      }
    } catch (_) {}
  }

  void setEnabled(bool nextEnabled) {
    _enabled = nextEnabled;
    final updated = seasonalSetEnabled(nextEnabled);
    if (updated != null) {
      _applyJsonState(updated, notify: false);
    }
    notifyListeners();
  }

  void toggleEnabled() => setEnabled(!_enabled);

  void setSeasonOverride(VirtualMumSeason? season) {
    _override = season;
    if (season != null && !_enabled) {
      _enabled = true;
      seasonalSetEnabled(true);
    }
    final updated = seasonalSetOverride(season?.name ?? 'auto');
    if (updated != null) {
      _applyJsonState(updated, notify: false);
    }
    notifyListeners();
  }

  String emojiFor(VirtualMumSeason season) {
    switch (season) {
      case VirtualMumSeason.winter:
        return '❄️';
      case VirtualMumSeason.spring:
        return '🌸';
      case VirtualMumSeason.summer:
        return '☀️';
      case VirtualMumSeason.autumn:
        return '🍂';
    }
  }

  String labelArFor(VirtualMumSeason season) {
    switch (season) {
      case VirtualMumSeason.winter:
        return 'الشتاء (ثلج)';
      case VirtualMumSeason.spring:
        return 'الربيع (أزهار)';
      case VirtualMumSeason.summer:
        return 'الصيف (شمس دافئة)';
      case VirtualMumSeason.autumn:
        return 'الخريف (أوراق)';
    }
  }

  Color accentColorFor(VirtualMumSeason season, AppPalette p) {
    switch (season) {
      case VirtualMumSeason.winter:
        return const Color(0xFF9ED4FF);
      case VirtualMumSeason.spring:
        return const Color(0xFFFFA9CE);
      case VirtualMumSeason.summer:
        return p.amberGlow;
      case VirtualMumSeason.autumn:
        return const Color(0xFFFF9A3C);
    }
  }
}

/// Top header button (❄️ / 🌸 / ☀️ / 🍂) to enable/disable the seasonal effect or switch seasons in 1 menu tap.
class SeasonToggleButton extends StatelessWidget {
  final bool compact;

  const SeasonToggleButton({super.key, this.compact = true});

  @override
  Widget build(BuildContext context) {
    final ctrl = SeasonalController.instance;
    ctrl.syncFromPlatform();

    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final p = AppTheme.of(context);
        final active = ctrl.enabled;
        final season = ctrl.effectiveSeason;
        final emoji = ctrl.emojiFor(season);
        final accent = ctrl.accentColorFor(season, p);

        return PopupMenuButton<String>(
          tooltip: 'تأثير الفصول (تشغيل / إيقاف / تبديل)',
          onSelected: (val) {
            if (val == 'toggle') {
              ctrl.toggleEnabled();
            } else if (val == 'auto') {
              ctrl.setSeasonOverride(null);
            } else {
              ctrl.setSeasonOverride(parseSeasonOrNull(val));
            }
          },
          itemBuilder: (ctx) => [
            PopupMenuItem<String>(
              value: 'toggle',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    active
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 17,
                  ),
                  const SizedBox(width: 8),
                  Text(active ? 'إيقاف تأثير الفصول' : 'تشغيل تأثير الفصول'),
                ],
              ),
            ),
            const PopupMenuDivider(),
            PopupMenuItem<String>(
              value: 'auto',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    ctrl.override == null
                        ? Icons.check_circle_rounded
                        : Icons.autorenew_rounded,
                    size: 17,
                    color: ctrl.override == null ? p.primary : p.textMuted,
                  ),
                  const SizedBox(width: 8),
                  const Text('تلقائي (حسب الفصل)'),
                ],
              ),
            ),
            for (final s in VirtualMumSeason.values)
              PopupMenuItem<String>(
                value: s.name,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(ctrl.emojiFor(s)),
                    const SizedBox(width: 8),
                    Text(
                      ctrl.labelArFor(s),
                      style: TextStyle(
                        fontWeight: ctrl.override == s
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: ctrl.override == s ? p.primary : null,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          child: Semantics(
            button: true,
            excludeSemantics: true,
            label: active
                ? 'تأثير الفصول شغال: ${ctrl.labelArFor(season)}'
                : 'تأثير الفصول متوقف',
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 8 : 10,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: active
                    ? accent.withValues(alpha: p.isDark ? 0.16 : 0.22)
                    : p.cardSurface.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: active ? accent.withValues(alpha: 0.55) : p.borderSubtle,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    emoji,
                    style: TextStyle(
                      fontSize: compact ? 15 : 14,
                      color: active ? null : p.textMuted,
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 5),
                    Text(
                      active ? 'الفصول' : 'متوقف',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: active ? p.textPrimary : p.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Decorative non-interactive seasonal cap: piled snow + mini snowman (winter), blossom trim (spring),
/// golden shimmer (summer), or fallen leaves rim (autumn).
/// Supports [topCap] above the chat composer and bottom accent below onboarding welcome cards.
class SeasonalEdgeCap extends StatelessWidget {
  final bool topCap;
  final double height;
  final bool isDark;

  const SeasonalEdgeCap({
    super.key,
    this.topCap = true,
    this.height = 24,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final ctrl = SeasonalController.instance;
    ctrl.syncFromPlatform();

    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        if (!ctrl.enabled) return const SizedBox.shrink();
        final season = ctrl.effectiveSeason;
        return IgnorePointer(
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _SeasonalEdgePainter(
                  season: season,
                  topCap: topCap,
                  isDark: isDark,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SeasonalEdgePainter extends CustomPainter {
  final VirtualMumSeason season;
  final bool topCap;
  final bool isDark;

  const _SeasonalEdgePainter({
    required this.season,
    required this.topCap,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 20 || size.height <= 4) return;
    switch (season) {
      case VirtualMumSeason.winter:
        _paintWinter(canvas, size);
        break;
      case VirtualMumSeason.spring:
        _paintSpring(canvas, size);
        break;
      case VirtualMumSeason.summer:
        _paintSummer(canvas, size);
        break;
      case VirtualMumSeason.autumn:
        _paintAutumn(canvas, size);
        break;
    }
  }

  void _paintWinter(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final baseY = topCap ? h : 0.0;
    final dir = topCap ? -1.0 : 1.0;

    final driftPaint = Paint()
      ..color = isDark ? const Color(0xFFF3F8FF) : const Color(0xFFE3F1FF)
      ..style = PaintingStyle.fill;
    final rimPaint = Paint()
      ..color = isDark
          ? const Color(0xFFB5D8FF).withValues(alpha: 0.65)
          : const Color(0xFF9AC9FA).withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final path = Path();
    final margin = 20.0;
    path.moveTo(margin, baseY);
    path.quadraticBezierTo(margin + 18, baseY + dir * 7.5, w * 0.18, baseY + dir * 5.2);
    path.quadraticBezierTo(w * 0.34, baseY + dir * 8.5, w * 0.50, baseY + dir * 4.0);
    path.quadraticBezierTo(w * 0.68, baseY + dir * 8.2, w * 0.84, baseY + dir * 5.5);
    path.quadraticBezierTo(w - margin - 14, baseY + dir * 7.2, w - margin, baseY);
    path.close();

    canvas.drawPath(path, driftPaint);
    canvas.drawPath(path, rimPaint);

    // Mini cute snowman silhouette resting on the snowbank
    final sx = topCap ? w * 0.80 : w * 0.20;
    final snowColor = isDark ? Colors.white : const Color(0xFFEDF6FF);
    final manPaint = Paint()..color = snowColor;
    final outlinePaint = Paint()
      ..color = const Color(0xFF95C4F8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final bodyR = math.min(7.5, h * 0.34);
    final headR = bodyR * 0.70;
    final bodyCenterY = baseY + dir * (bodyR + 2.5);
    final headCenterY = bodyCenterY + dir * (bodyR + headR * 0.72);

    canvas.drawCircle(Offset(sx, bodyCenterY), bodyR, manPaint);
    canvas.drawCircle(Offset(sx, bodyCenterY), bodyR, outlinePaint);
    canvas.drawCircle(Offset(sx, headCenterY), headR, manPaint);
    canvas.drawCircle(Offset(sx, headCenterY), headR, outlinePaint);

    // Cozy scarf & eyes
    final scarfPaint = Paint()
      ..color = const Color(0xFFFF7A6B)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final neckY = (bodyCenterY + headCenterY) / 2;
    canvas.drawLine(
      Offset(sx - headR * 0.72, neckY),
      Offset(sx + headR * 0.72, neckY),
      scarfPaint,
    );
    final eyePaint = Paint()..color = const Color(0xFF28344A);
    canvas.drawCircle(Offset(sx - 1.7, headCenterY + dir * 0.6), 0.9, eyePaint);
    canvas.drawCircle(Offset(sx + 1.7, headCenterY + dir * 0.6), 0.9, eyePaint);
  }

  void _paintSpring(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final baseY = topCap ? h : 0.0;
    final dir = topCap ? -1.0 : 1.0;

    final vinePaint = Paint()
      ..color = const Color(0xFFB8F2C9).withValues(alpha: isDark ? 0.72 : 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    final path = Path()
      ..moveTo(22, baseY + dir * 2)
      ..quadraticBezierTo(w * 0.28, baseY + dir * 7.5, w * 0.55, baseY + dir * 3.5)
      ..quadraticBezierTo(w * 0.78, baseY + dir * 7.0, w - 22, baseY + dir * 2);
    canvas.drawPath(path, vinePaint);

    final petalPaint = Paint()..color = const Color(0xFFFF9FC4);
    final lightPetal = Paint()..color = const Color(0xFFFFD1E4);
    final spots = [w * 0.19, w * 0.44, w * 0.76, w * 0.83];
    for (int i = 0; i < spots.length; i++) {
      final cx = spots[i];
      final cy = baseY + dir * (i.isEven ? 6.5 : 5.0);
      for (int p = 0; p < 5; p++) {
        final a = p * (math.pi * 2 / 5);
        canvas.drawCircle(
          Offset(cx + math.cos(a) * 3.1, cy + math.sin(a) * 3.1),
          2.0,
          i.isEven ? petalPaint : lightPetal,
        );
      }
      canvas.drawCircle(Offset(cx, cy), 1.6, Paint()..color = const Color(0xFFFFD54A));
    }
  }

  void _paintSummer(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final baseY = topCap ? h : 0.0;
    final dir = topCap ? -1.0 : 1.0;

    final glowPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          const Color(0xFFFFD54A).withValues(alpha: 0.0),
          const Color(0xFFFFC107).withValues(alpha: isDark ? 0.55 : 0.45),
          const Color(0xFFFFD54A).withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6;
    canvas.drawLine(
      Offset(22, baseY + dir * 2.5),
      Offset(w - 22, baseY + dir * 2.5),
      glowPaint,
    );

    final sx = topCap ? w * 0.82 : w * 0.18;
    final sy = baseY + dir * 7.0;
    canvas.drawCircle(
      Offset(sx, sy),
      5.5,
      Paint()..color = const Color(0xFFFFD54A).withValues(alpha: 0.9),
    );
    canvas.drawCircle(
      Offset(sx, sy),
      9.0,
      Paint()..color = const Color(0xFFFFE89A).withValues(alpha: 0.28),
    );
  }

  void _paintAutumn(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final baseY = topCap ? h : 0.0;
    final dir = topCap ? -1.0 : 1.0;

    final rimPaint = Paint()
      ..color = const Color(0xFFFF9A3C).withValues(alpha: isDark ? 0.55 : 0.48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    final wave = Path()
      ..moveTo(22, baseY + dir * 2.2)
      ..quadraticBezierTo(w * 0.35, baseY + dir * 6.5, w * 0.65, baseY + dir * 3.0)
      ..quadraticBezierTo(w * 0.84, baseY + dir * 6.0, w - 22, baseY + dir * 2.2);
    canvas.drawPath(wave, rimPaint);

    final leafColors = [
      const Color(0xFFFF9A3C),
      const Color(0xFFD9622B),
      const Color(0xFFE0A526),
    ];
    final xs = [w * 0.22, w * 0.52, w * 0.78, w * 0.84];
    for (int i = 0; i < xs.length; i++) {
      final lx = xs[i];
      final ly = baseY + dir * (6.2 + (i % 2) * 2.5);
      canvas.save();
      canvas.translate(lx, ly);
      canvas.rotate((i.isEven ? 0.4 : -0.35));
      final leaf = Path()
        ..moveTo(0, -4.5)
        ..quadraticBezierTo(4.2, 0, 0, 4.5)
        ..quadraticBezierTo(-4.2, 0, 0, -4.5);
      canvas.drawPath(leaf, Paint()..color = leafColors[i % leafColors.length]);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SeasonalEdgePainter oldDelegate) =>
      oldDelegate.season != season ||
      oldDelegate.topCap != topCap ||
      oldDelegate.isDark != isDark;
}
