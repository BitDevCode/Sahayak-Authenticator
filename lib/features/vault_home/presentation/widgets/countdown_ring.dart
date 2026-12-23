import 'dart:math' as math;

// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// CustomPainter 30-second (or custom period) TOTP countdown ring.
///
/// Switches cleanly to `colorScheme.error` when `<= 5s` remain (`isExpiringSoon`).
class OtpCountdownRing extends StatelessWidget {
  const OtpCountdownRing({
    required this.remainingSeconds,
    required this.progress,
    required this.isExpiringSoon,
    this.size = 44,
    super.key,
  });

  final int remainingSeconds;
  final double progress;
  final bool isExpiringSoon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final activeColor = isExpiringSoon
        ? colorScheme.error
        : colorScheme.primary;
    final trackColor = isExpiringSoon
        ? colorScheme.errorContainer
        : colorScheme.surfaceContainerHighest;

    return RepaintBoundary(
      child: Semantics(
        label: l10n.homeCountdownSemantic(remainingSeconds),
        excludeSemantics: true,
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _CountdownRingPainter(
              progress: progress.clamp(0.0, 1.0),
              activeColor: activeColor,
              trackColor: trackColor,
              strokeWidth: 3.5,
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$remainingSeconds',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: activeColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _CountdownRingPainter extends CustomPainter {
  const _CountdownRingPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color activeColor;
  final Color trackColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final arcPaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);

    final sweepAngle = 2 * math.pi * progress;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweepAngle,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor;
}
