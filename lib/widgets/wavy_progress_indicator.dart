import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Material 3 Expressive-inspired animated wavy linear progress indicator.
///
/// Pass [value] in `0.0..1.0` for determinate progress, or `null` for an
/// indeterminate traveling wave.
class WavyProgressIndicator extends StatefulWidget {
  final double? value;
  final Color color;
  final Color trackColor;
  final double height;
  final double strokeWidth;
  final double wavelength;
  final double amplitude;

  const WavyProgressIndicator({
    super.key,
    required this.value,
    required this.color,
    required this.trackColor,
    this.height = 12,
    this.strokeWidth = 4,
    this.wavelength = 28,
    this.amplitude = 2.8,
  });

  @override
  State<WavyProgressIndicator> createState() => _WavyProgressIndicatorState();
}

class _WavyProgressIndicatorState extends State<WavyProgressIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _phaseController;
  double _displayValue = 0.0;
  double _fromValue = 0.0;
  double _targetValue = 0.0;
  double _lerpT = 1.0;

  @override
  void initState() {
    super.initState();
    _displayValue = (widget.value ?? 0.0).clamp(0.0, 1.0);
    _fromValue = _displayValue;
    _targetValue = _displayValue;
    _phaseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..addListener(_onTick);
    _phaseController.repeat();
  }

  void _onTick() {
    if (_lerpT < 1.0) {
      _lerpT = (_lerpT + 0.14).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(_lerpT);
      _displayValue = _fromValue + (_targetValue - _fromValue) * eased;
    }
  }

  @override
  void didUpdateWidget(covariant WavyProgressIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.value;
    if (next != null) {
      final clamped = next.clamp(0.0, 1.0);
      if ((clamped - _targetValue).abs() > 0.0005) {
        _fromValue = _displayValue;
        _targetValue = clamped;
        _lerpT = 0.0;
      }
    }
  }

  @override
  void dispose() {
    _phaseController.removeListener(_onTick);
    _phaseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: AnimatedBuilder(
        animation: _phaseController,
        builder: (context, _) {
          return CustomPaint(
            painter: _WavyProgressPainter(
              progress: widget.value == null ? null : _displayValue,
              phase: _phaseController.value,
              color: widget.color,
              trackColor: widget.trackColor,
              strokeWidth: widget.strokeWidth,
              wavelength: widget.wavelength,
              amplitude: widget.amplitude,
            ),
          );
        },
      ),
    );
  }
}

class _WavyProgressPainter extends CustomPainter {
  final double? progress;
  final double phase;
  final Color color;
  final Color trackColor;
  final double strokeWidth;
  final double wavelength;
  final double amplitude;

  const _WavyProgressPainter({
    required this.progress,
    required this.phase,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
    required this.wavelength,
    required this.amplitude,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final pad = strokeWidth / 2;
    final usableWidth = size.width - strokeWidth;
    if (usableWidth <= 0) return;

    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final activePaint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final gap = strokeWidth + 3;

    if (progress == null) {
      // Indeterminate traveling wavy segment across the track.
      const segmentFraction = 0.42;
      final segWidth = usableWidth * segmentFraction;
      final travel = usableWidth + segWidth;
      final rawStart = pad - segWidth + (phase * travel);
      final rawEnd = rawStart + segWidth;
      final segStart = rawStart.clamp(pad, size.width - pad);
      final segEnd = rawEnd.clamp(pad, size.width - pad);

      if (segStart - gap > pad) {
        canvas.drawLine(
          Offset(pad, centerY),
          Offset(segStart - gap, centerY),
          trackPaint,
        );
      }
      if (segEnd + gap < size.width - pad) {
        canvas.drawLine(
          Offset(segEnd + gap, centerY),
          Offset(size.width - pad, centerY),
          trackPaint,
        );
      }
      if (segEnd > segStart + 2) {
        _drawWave(canvas, segStart, segEnd, centerY, activePaint);
      }
      return;
    }

    final p = progress!.clamp(0.0, 1.0);
    final activeEnd = pad + (usableWidth * p);

    if (p <= 0.002) {
      canvas.drawLine(
        Offset(pad, centerY),
        Offset(size.width - pad, centerY),
        trackPaint,
      );
      return;
    }

    _drawWave(canvas, pad, activeEnd, centerY, activePaint);

    final trackStart = activeEnd + gap;
    if (trackStart < size.width - pad) {
      canvas.drawLine(
        Offset(trackStart, centerY),
        Offset(size.width - pad, centerY),
        trackPaint,
      );
    }
  }

  void _drawWave(
    Canvas canvas,
    double startX,
    double endX,
    double centerY,
    Paint paint,
  ) {
    final path = Path();
    const step = 2.0;
    final phaseShift = phase * 2 * math.pi;
    final length = endX - startX;
    // Taper gently at the very start/end so rounded caps look crisp.
    final taperDist = math.min(6.0, length / 2);

    bool first = true;
    for (double x = startX; x <= endX; x += step) {
      final edgeFactor = taperDist <= 0
          ? 1.0
          : math.min((x - startX) / taperDist, (endX - x) / taperDist).clamp(0.0, 1.0);
      final y = centerY +
          math.sin(((x / wavelength) * 2 * math.pi) - phaseShift) *
              amplitude *
              edgeFactor;
      if (first) {
        path.moveTo(x, y);
        first = false;
      } else {
        path.lineTo(x, y);
      }
    }
    path.lineTo(endX, centerY);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _WavyProgressPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.phase != phase ||
        oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.wavelength != wavelength ||
        oldDelegate.amplitude != amplitude;
  }
}
