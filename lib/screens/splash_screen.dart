import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_localizations.dart';

/// Official **Parq** logo emblem rendered directly from `assets/icon/parq_icon.png`
/// (bold white `Q` with `#00C676` emerald dot on the lower right).
class ParqEmblem extends StatelessWidget {
  /// Bounding square dimension in logical pixels.
  final double size;

  /// Corner radius for [ClipRRect] framing when [seamlessDarkFade] is `false`.
  final double borderRadius;

  /// Feathers the dark background margin seamlessly onto `#0B0C12`.
  final bool seamlessDarkFade;

  /// Creates a [ParqEmblem].
  const ParqEmblem({
    super.key,
    this.size = 96,
    this.borderRadius = 20,
    this.seamlessDarkFade = false,
  });

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      'assets/icon/parq_icon.png',
      key: const Key('parq_emblem_image'),
      width: size,
      height: size,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
    );

    if (seamlessDarkFade) {
      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => const RadialGradient(
          colors: <Color>[
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: <double>[0.0, 0.56, 0.94],
        ).createShader(bounds),
        child: image,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: image,
    );
  }
}

/// 3.0-second cinematic splash screen matching `Parq 3s Cinematic Splash Preview_2.html`.
///
/// Features:
/// - Carbon Black (`#0B0C12`) canvas with subtle Deep Slate (`#141620`) depth
/// - Scrolling perspective parking grid (`46%` height) with vertical fade mask,
///   central guide-lane glow, and curved emerald/mint light arcs
/// - Pulsating radial emerald/mint ambient glow behind the logo (`2.4s` cycle)
/// - Exact geometric white `Q` monogram with emerald `#00C676` dot (`qEnter` + `dotPop`)
/// - `Parq.` wordmark with emerald period & `Find • Reserve • Park` tagline (`slideUpFade`)
/// - Auto-navigates via `Navigator.pushReplacement` + `450ms` [FadeTransition] at `3.0s`.
class ParqSplashScreen extends StatefulWidget {
  /// Destination widget displayed once the 3-second splash completes.
  final Widget nextScreen;

  /// Creates a [ParqSplashScreen].
  const ParqSplashScreen({
    super.key,
    required this.nextScreen,
  });

  @override
  State<ParqSplashScreen> createState() => _ParqSplashScreenState();
}

class _ParqSplashScreenState extends State<ParqSplashScreen>
    with SingleTickerProviderStateMixin {
  static const Color _carbonBlack = Color(0xFF0B0C12);
  static const Color _deepSlate = Color(0xFF141620);
  static const Color _electricEmerald = Color(0xFF00C676);
  static const Color _neonMint = Color(0xFF46FF88);

  late final AnimationController _controller;
  late final Animation<double> _qEnter;
  late final Animation<double> _dotPopScale;
  late final Animation<double> _dotPopOpacity;
  late final Animation<double> _wordmarkSlideFade;
  late final Animation<double> _taglineSlideFade;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );

    // qEnter: 0.0s – 0.90s, cubic-bezier(0.16, 1, 0.3, 1)
    _qEnter = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.90 / 3.0, curve: Cubic(0.16, 1.0, 0.3, 1.0)),
    );

    // dotPop: 0.45s – 1.10s, spring overshoot scale cubic-bezier(0.34, 1.56, 0.64, 1)
    _dotPopScale = CurvedAnimation(
      parent: _controller,
      curve: const Interval(
        0.45 / 3.0,
        1.10 / 3.0,
        curve: Cubic(0.34, 1.56, 0.64, 1.0),
      ),
    );
    _dotPopOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.45 / 3.0, 0.72 / 3.0, curve: Curves.easeOut),
    );

    // slideUpFade wordmark: 0.55s – 1.30s, cubic-bezier(0.16, 1, 0.3, 1)
    _wordmarkSlideFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(
        0.55 / 3.0,
        1.30 / 3.0,
        curve: Cubic(0.16, 1.0, 0.3, 1.0),
      ),
    );

    // slideUpFade tagline: 0.85s – 1.60s, cubic-bezier(0.16, 1, 0.3, 1)
    _taglineSlideFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(
        0.85 / 3.0,
        1.60 / 3.0,
        curve: Cubic(0.16, 1.0, 0.3, 1.0),
      ),
    );

    _controller.addStatusListener(_handleStatusChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _controller.forward(from: 0.0);
    });
  }

  void _handleStatusChanged(AnimationStatus status) {
    if (status != AnimationStatus.completed || _hasNavigated) {
      return;
    }
    if (!mounted) {
      return;
    }
    _hasNavigated = true;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, _, _) => widget.nextScreen,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeInOut,
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  TextSpan _buildTaglineSpan(String text) {
    final separator = text.contains('•') ? '•' : (text.contains('·') ? '·' : null);
    if (separator == null) {
      return TextSpan(text: text);
    }
    final parts = text.split(separator);
    final spans = <InlineSpan>[];
    for (int i = 0; i < parts.length; i++) {
      spans.add(TextSpan(text: parts[i]));
      if (i < parts.length - 1) {
        spans.add(
          TextSpan(
            text: separator,
            style: const TextStyle(color: _electricEmerald),
          ),
        );
      }
    }
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final screenHeight = MediaQuery.sizeOf(context).height;

    return Scaffold(
      backgroundColor: _carbonBlack,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Subtle Carbon Black + Deep Slate depth + faint top emerald glow.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.0, 1.0),
                radius: 1.05,
                colors: <Color>[
                  _deepSlate.withValues(alpha: 0.90),
                  _carbonBlack,
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.0, -0.50),
                radius: 0.90,
                colors: <Color>[
                  _electricEmerald.withValues(alpha: 0.08),
                  Colors.transparent,
                ],
              ),
            ),
          ),

          // Bottom 46% perspective parking grid, fade mask, lane glow & arcs.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: screenHeight * 0.46,
            child: IgnorePointer(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  stops: const <double>[0.0, 0.25, 0.75, 1.0],
                  colors: <Color>[
                    Colors.white,
                    Colors.white,
                    Colors.white.withValues(alpha: 0.45),
                    Colors.transparent,
                  ],
                ).createShader(bounds),
                child: RepaintBoundary(
                  child: CustomPaint(
                    key: const Key('parq_splash_perspective_grid'),
                    painter: _PerspectiveGaragePainter(
                      repaint: _controller,
                      progress: _controller,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Center logo stage, wordmark, and tagline.
          Center(
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 210,
                      height: 150,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          // Pulsating radial emerald/mint ambient glow (2.4s cycle).
                          AnimatedBuilder(
                            animation: _controller,
                            builder: (context, _) {
                              final elapsedSeconds = _controller.value * 3.0;
                              final wave = 0.5 -
                                  0.5 *
                                      math.cos(
                                        2 * math.pi * (elapsedSeconds / 2.4),
                                      );
                              final glowScale = 0.88 + (1.16 - 0.88) * wave;
                              final glowOpacity =
                                  (0.65 + (1.0 - 0.65) * wave).clamp(0.0, 1.0);

                              return Transform.scale(
                                scale: glowScale,
                                child: Opacity(
                                  key: const Key('parq_splash_ambient_glow'),
                                  opacity: glowOpacity,
                                  child: Container(
                                    width: 210,
                                    height: 210,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: RadialGradient(
                                        colors: <Color>[
                                          _neonMint.withValues(alpha: 0.28),
                                          _electricEmerald.withValues(
                                            alpha: 0.12,
                                          ),
                                          Colors.transparent,
                                        ],
                                        stops: const <double>[0.0, 0.45, 0.72],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),

                          // Geometric white Q monogram + emerald dot (qEnter + dotPop).
                          AnimatedBuilder(
                            animation: _controller,
                            builder: (context, _) {
                              final qT = _qEnter.value;
                              final qOpacity = qT.clamp(0.0, 1.0);
                              final qScale = 0.72 + 0.28 * qT;
                              final qTranslateY = 12.0 * (1.0 - qT);

                              return Opacity(
                                key: const Key('parq_splash_q_opacity'),
                                opacity: qOpacity,
                                child: Transform.translate(
                                  offset: Offset(0, qTranslateY),
                                  child: Transform.scale(
                                    scale: qScale,
                                    child: RepaintBoundary(
                                      child: CustomPaint(
                                        key: const Key(
                                          'parq_splash_q_monogram',
                                        ),
                                        size: const Size.square(116),
                                        painter: _ParqQMonogramPainter(
                                          repaint: _controller,
                                          dotScale: _dotPopScale,
                                          dotOpacity: _dotPopOpacity,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // "Parq." wordmark with emerald period (slideUpFade).
                    AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        final t = _wordmarkSlideFade.value;
                        return Opacity(
                          key: const Key('parq_splash_wordmark_opacity'),
                          opacity: t.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, 14.0 * (1.0 - t)),
                            child: child,
                          ),
                        );
                      },
                      child: const Text.rich(
                        TextSpan(
                          children: <InlineSpan>[
                            TextSpan(
                              text: 'Parq',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.9,
                                height: 1.0,
                              ),
                            ),
                            TextSpan(
                              text: '.',
                              style: TextStyle(
                                color: _electricEmerald,
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                height: 1.0,
                              ),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // "Find • Reserve • Park" tagline (slideUpFade).
                    AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        final t = _taglineSlideFade.value;
                        return Opacity(
                          key: const Key('parq_splash_tagline_opacity'),
                          opacity: t.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, 14.0 * (1.0 - t)),
                            child: child,
                          ),
                        );
                      },
                      child: Text.rich(
                        _buildTaglineSpan(l10n.t('taglineFindReservePark')),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Renders the exact SVG geometric white `Q` monogram and independently popped
/// emerald `#00C676` dot from `Parq 3s Cinematic Splash Preview_2.html`.
class _ParqQMonogramPainter extends CustomPainter {
  static const Color _electricEmerald = Color(0xFF00C676);

  final Animation<double> dotScale;
  final Animation<double> dotOpacity;

  const _ParqQMonogramPainter({
    required Listenable repaint,
    required this.dotScale,
    required this.dotOpacity,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 140.0;
    final sy = size.height / 140.0;

    canvas.save();
    canvas.scale(sx, sy);

    final qPath = Path()
      ..fillType = PathFillType.evenOdd
      // Outer Q path:
      // M64 16 C34.1766 16 10 40.1766 10 70 C10 99.8234 34.1766 124 64 124
      // H106.5 L88.8 106.3 C108.5 96.6 118 74.5 118 70 C118 40.1766 93.8234 16 64 16 Z
      ..moveTo(64, 16)
      ..cubicTo(34.1766, 16, 10, 40.1766, 10, 70)
      ..cubicTo(10, 99.8234, 34.1766, 124, 64, 124)
      ..lineTo(106.5, 124)
      ..lineTo(88.8, 106.3)
      ..cubicTo(108.5, 96.6, 118, 74.5, 118, 70)
      ..cubicTo(118, 40.1766, 93.8234, 16, 64, 16)
      ..close()
      // Inner counter path:
      // M64 36.5 C82.5015 36.5 97.5 51.4985 97.5 70 C97.5 77.7 94.9 84.8 90.5 90.5
      // L75.4 75.4 L60.8 90 L76.1 103.3 C72.3 103.4 68.2 103.5 64 103.5
      // C45.4985 103.5 30.5 88.5015 30.5 70 C30.5 51.4985 45.4985 36.5 64 36.5 Z
      ..moveTo(64, 36.5)
      ..cubicTo(82.5015, 36.5, 97.5, 51.4985, 97.5, 70)
      ..cubicTo(97.5, 77.7, 94.9, 84.8, 90.5, 90.5)
      ..lineTo(75.4, 75.4)
      ..lineTo(60.8, 90)
      ..lineTo(76.1, 103.3)
      ..cubicTo(72.3, 103.4, 68.2, 103.5, 64, 103.5)
      ..cubicTo(45.4985, 103.5, 30.5, 88.5015, 30.5, 70)
      ..cubicTo(30.5, 51.4985, 45.4985, 36.5, 64, 36.5)
      ..close();

    canvas.drawPath(
      qPath,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );

    // Emerald dot at (118, 115), radius 11.5 with dotPop scale & opacity.
    final opacity = dotOpacity.value.clamp(0.0, 1.0);
    final scale = math.max(0.0, dotScale.value);
    if (opacity > 0.005 && scale > 0.005) {
      canvas.drawCircle(
        const Offset(118, 115),
        11.5 * scale,
        Paint()
          ..color = _electricEmerald.withValues(alpha: opacity)
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ParqQMonogramPainter oldDelegate) => false;
}

/// Renders the animated bottom perspective parking grid, central guide-lane glow,
/// and curved emerald/mint light arcs matching the HTML splash reference.
class _PerspectiveGaragePainter extends CustomPainter {
  static const Color _electricEmerald = Color(0xFF00C676);
  static const Color _neonMint = Color(0xFF46FF88);

  final Animation<double> progress;

  const _PerspectiveGaragePainter({
    required Listenable repaint,
    required this.progress,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final centerX = w * 0.5;
    final horizonY = -h * 0.28;

    // 1. Converging vertical perspective lines (rgba(70, 255, 136, 0.22)).
    final verticalPaint = Paint()
      ..color = _neonMint.withValues(alpha: 0.22)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const int halfCols = 9;
    final colSpacingBottom = math.max(w * 0.145, 58.0);
    for (int i = -halfCols; i <= halfCols; i++) {
      final bottomX = centerX + i * colSpacingBottom;
      final topX = centerX + (bottomX - centerX) * 0.12;
      canvas.drawLine(Offset(topX, 0), Offset(bottomX, h), verticalPaint);
    }

    // 2. Scrolling horizontal perspective lines (1.1s gridMoveDown loop).
    final horizontalPaint = Paint()
      ..color = _electricEmerald.withValues(alpha: 0.28)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    final scrollPhase = ((progress.value * 3.0) / 1.1) % 1.0;
    const int rowCount = 12;
    for (int i = 0; i < rowCount; i++) {
      final normalized = (i + scrollPhase) / rowCount;
      final y = (h * (normalized * normalized)).clamp(0.0, h);
      // Slight horizon fade-in for upper rows.
      horizontalPaint.color = _electricEmerald.withValues(
        alpha: (0.28 * (0.25 + 0.75 * normalized)).clamp(0.0, 1.0),
      );
      canvas.drawLine(Offset(0, y), Offset(w, y), horizontalPaint);
    }

    // Keep horizonY referenced conceptually via subtle top vignette glow.
    final centerGlowRect = Rect.fromCenter(
      center: Offset(centerX, h * 0.92),
      width: w * 0.75,
      height: (h - horizonY) * 0.35,
    );
    canvas.drawOval(
      centerGlowRect,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            _electricEmerald.withValues(alpha: 0.14),
            Colors.transparent,
          ],
        ).createShader(centerGlowRect),
    );

    // 3. Central guide-lane vertical glow beam (overall 0.75 opacity).
    final laneRect = Rect.fromLTWH(centerX - 1.5, 0, 3.0, h);
    canvas.drawLine(
      Offset(centerX, h),
      Offset(centerX, 0),
      Paint()
        ..color = _electricEmerald.withValues(alpha: 0.26)
        ..strokeWidth = 16.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawLine(
      Offset(centerX, h),
      Offset(centerX, 0),
      Paint()
        ..color = _neonMint.withValues(alpha: 0.42)
        ..strokeWidth = 6.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawRect(
      laneRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          stops: const <double>[0.0, 0.55, 1.0],
          colors: <Color>[
            _neonMint.withValues(alpha: 0.75),
            _electricEmerald.withValues(alpha: 0.225),
            Colors.transparent,
          ],
        ).createShader(laneRect),
    );

    // 4. Curved emerald/mint light arcs (garage-arc-left & garage-arc-right).
    final scaleFactor = math.min(1.15, math.max(0.85, w / 360.0));
    final arcW = 220.0 * scaleFactor;
    final arcH = 280.0 * scaleFactor;

    final leftArcRect = Rect.fromLTWH(
      -130.0 * scaleFactor,
      h - arcH + 30.0 * scaleFactor,
      arcW,
      arcH,
    );
    canvas.drawArc(
      leftArcRect,
      -math.pi * 0.42,
      math.pi * 0.84,
      false,
      Paint()
        ..color = _neonMint.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawArc(
      leftArcRect,
      -math.pi * 0.42,
      math.pi * 0.84,
      false,
      Paint()
        ..color = _neonMint.withValues(alpha: 0.38)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    final rightArcRect = Rect.fromLTWH(
      w - 90.0 * scaleFactor,
      h - arcH + 30.0 * scaleFactor,
      arcW,
      arcH,
    );
    canvas.drawArc(
      rightArcRect,
      math.pi * 0.58,
      math.pi * 0.84,
      false,
      Paint()
        ..color = _electricEmerald.withValues(alpha: 0.26)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawArc(
      rightArcRect,
      math.pi * 0.58,
      math.pi * 0.84,
      false,
      Paint()
        ..color = _electricEmerald.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _PerspectiveGaragePainter oldDelegate) => false;
}
