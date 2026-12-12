import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Controls whether continuous ambient background animations run.
class AmbientMotionScope extends InheritedWidget {
  final bool enabled;

  const AmbientMotionScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  static bool isEnabled(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AmbientMotionScope>();
    final osDisabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return (scope?.enabled ?? true) && !osDisabled;
  }

  @override
  bool updateShouldNotify(AmbientMotionScope oldWidget) => enabled != oldWidget.enabled;
}

/// Animated nebula/aurora backdrop with floating particles and orbital glow rings.
class CosmicAuroraBackdrop extends StatefulWidget {
  final Widget child;
  final bool roastingMode;
  final bool calmVeil;

  const CosmicAuroraBackdrop({
    super.key,
    required this.child,
    this.roastingMode = false,
    this.calmVeil = false,
  });

  @override
  State<CosmicAuroraBackdrop> createState() => _CosmicAuroraBackdropState();
}

class _CosmicAuroraBackdropState extends State<CosmicAuroraBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _motionActive = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shouldAnimate = AmbientMotionScope.isEnabled(context);
    if (shouldAnimate && !_motionActive) {
      _motionActive = true;
      _controller.repeat();
    } else if (!shouldAnimate && _motionActive) {
      _motionActive = false;
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return CustomPaint(
                painter: _AuroraCosmosPainter(
                  progress: _controller.value,
                  roastingMode: widget.roastingMode,
                ),
                size: Size.infinite,
              );
            },
          ),
        ),
        if (widget.calmVeil)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.deepSpace.withValues(alpha: 0.56),
                ),
              ),
            ),
          ),
        widget.child,
      ],
    );
  }
}

class _AuroraCosmosPainter extends CustomPainter {
  final double progress;
  final bool roastingMode;

  const _AuroraCosmosPainter({
    required this.progress,
    required this.roastingMode,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final theta = progress * 2 * math.pi;

    // Deep cosmos gradient base
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: roastingMode
            ? const [Color(0xFF0A0614), Color(0xFF190C1C), Color(0xFF0A0D1D)]
            : const [Color(0xFF050817), Color(0xFF0B112B), Color(0xFF0D182F)],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    // Morphing ambient aurora blobs
    _drawGlowOrb(
      canvas,
      size,
      center: Offset(
        size.width * (0.82 + 0.10 * math.cos(theta)),
        size.height * (0.16 + 0.08 * math.sin(theta * 1.2)),
      ),
      radius: math.max(size.width, size.height) * 0.48,
      color: roastingMode ? const Color(0xFFFF5E4D) : AppTheme.coral,
      alpha: roastingMode ? 0.25 : 0.19,
    );

    _drawGlowOrb(
      canvas,
      size,
      center: Offset(
        size.width * (0.18 + 0.09 * math.sin(theta)),
        size.height * (0.28 + 0.11 * math.cos(theta * 0.8)),
      ),
      radius: math.max(size.width, size.height) * 0.52,
      color: roastingMode ? const Color(0xFFF59E0B) : AppTheme.violet,
      alpha: roastingMode ? 0.20 : 0.22,
    );

    _drawGlowOrb(
      canvas,
      size,
      center: Offset(
        size.width * (0.68 + 0.12 * math.sin(theta + 1.4)),
        size.height * (0.82 + 0.07 * math.cos(theta * 1.1)),
      ),
      radius: math.max(size.width, size.height) * 0.46,
      color: roastingMode ? const Color(0xFFEC4899) : AppTheme.teal,
      alpha: 0.17,
    );

    // Subtle futuristic orbital halo rings
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final haloCenter = Offset(size.width * 0.5, size.height * 0.18);
    for (var i = 0; i < 3; i++) {
      final baseR = (110.0 + i * 74.0) + 8.0 * math.sin(theta + i);
      ringPaint.color = (roastingMode ? AppTheme.amberGlow : AppTheme.teal)
          .withValues(alpha: 0.065 - i * 0.014);
      canvas.drawCircle(haloCenter, baseR, ringPaint);
    }

    // Subtle cyber grid accent lines near upper horizon
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.025)
      ..strokeWidth = 0.8;
    const step = 76.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height * 0.45), gridPaint);
    }

    // Floating twinkling bokeh particles (lighter count on mobile for smooth 60fps)
    final starCount = kIsWeb ? 28 : 16;
    final starPaint = Paint();
    for (var i = 0; i < starCount; i++) {
      final seedA = math.sin(i * 12.9898) * 43758.5453;
      final fx = seedA - seedA.floorToDouble();
      final seedB = math.sin((i + 17) * 78.233) * 19341.123;
      final fy = seedB - seedB.floorToDouble();

      final dx = fx * size.width + 14.0 * math.sin(theta + i * 0.7);
      final dy = ((fy - progress * (0.12 + (i % 3) * 0.04)) % 1.0) * size.height;
      final twinkle = 0.25 + 0.55 * (0.5 + 0.5 * math.sin(theta * 2 + i * 1.3));
      final r = 1.2 + (i % 3) * 0.9;

      starPaint.color = (i % 4 == 0
              ? AppTheme.coral
              : (i % 3 == 0 ? AppTheme.teal : Colors.white))
          .withValues(alpha: twinkle * 0.52);
      canvas.drawCircle(Offset(dx, dy < 0 ? dy + size.height : dy), r, starPaint);
    }
  }

  void _drawGlowOrb(
    Canvas canvas,
    Size size, {
    required Offset center,
    required double radius,
    required Color color,
    required double alpha,
  }) {
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: alpha * 0.35),
          color.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(_AuroraCosmosPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.roastingMode != roastingMode;
}

/// Translucent glassmorphic card with luminous gradient border and soft glow.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? glowColor;
  final double borderRadius;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.glowColor,
    this.borderRadius = 20,
  });

  @override
  Widget build(BuildContext context) {
    final accent = glowColor ?? AppTheme.teal;
    final cardBody = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF1B2748).withValues(alpha: kIsWeb ? 0.84 : 0.92),
            const Color(0xFF0F172F).withValues(alpha: kIsWeb ? 0.90 : 0.96),
          ],
        ),
        border: Border.all(
          color: glowColor != null
              ? glowColor!.withValues(alpha: 0.36)
              : Colors.white.withValues(alpha: 0.13),
          width: 1.1,
        ),
      ),
      child: child,
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.14),
            blurRadius: kIsWeb ? 24 : 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: kIsWeb
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: cardBody,
              )
            : cardBody,
      ),
    );
  }
}

/// Small animated equalizer waves displayed while audio is playing or loading.
class VoiceWaveformBadge extends StatefulWidget {
  final bool active;
  final Color color;

  const VoiceWaveformBadge({
    super.key,
    required this.active,
    this.color = AppTheme.teal,
  });

  @override
  State<VoiceWaveformBadge> createState() => _VoiceWaveformBadgeState();
}

class _VoiceWaveformBadgeState extends State<VoiceWaveformBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(VoiceWaveformBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    final shouldRun = widget.active && AmbientMotionScope.isEnabled(context);
    if (shouldRun && !_running) {
      _running = true;
      _ctrl.repeat(reverse: true);
    } else if (!shouldRun && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: List.generate(4, (i) {
            final wave = widget.active
                ? (0.35 + 0.65 * math.sin((_ctrl.value * math.pi) + i * 0.9).abs())
                : 0.35;
            return Container(
              width: 2.5,
              height: 12 * wave,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        );
      },
    );
  }
}
