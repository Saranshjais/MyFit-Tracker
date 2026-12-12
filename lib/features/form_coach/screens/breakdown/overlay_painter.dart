import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../analysis/set_analysis.dart';
import '../../engine/pose.dart';
import '../skeleton_painter.dart';

/// Draws over the video, in picture pixels: the body's joint lines (joints
/// of failed checks in the fault colour), numbered markers on the joints the
/// live values are measured at, a dotted trail of the tracked point and the
/// dotted guide line.
class BreakdownOverlayPainter extends CustomPainter {
  BreakdownOverlayPainter({
    required this.series,
    required this.frame,
    required this.faultJoints,
    required this.markers,
    required this.markerColors,
    required this.good,
    required this.fault,
    required this.trail,
    required this.lineLabel,
  });

  final AnalysisSeries series;
  final int frame;
  final Set<Joint> faultJoints;

  /// Joints to number, in order (1 = first live value).
  final List<Joint?> markers;
  final List<Color> markerColors;
  final Color good;
  final Color fault;
  final Color trail;
  final String? lineLabel;

  static const _trailLength = Duration(milliseconds: 1500);

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 100;
    _guideLine(canvas, size, unit);
    _trail(canvas, unit);
    final pose = frame < series.poses.length ? series.poses[frame] : null;
    if (pose == null) return;
    bool seen(Joint j) => pose.likelihood(j) >= 0.5;

    final line = Paint()..strokeCap = StrokeCap.round;
    for (final (a, b) in SkeletonPainter.bones) {
      if (!seen(a) || !seen(b)) continue;
      final bad = faultJoints.contains(a) || faultJoints.contains(b);
      line
        ..color = bad ? fault : good
        ..strokeWidth = unit * (bad ? 1.2 : 0.8);
      canvas.drawLine(pose[a], pose[b], line);
    }
    final dot = Paint();
    for (final j in Joint.values) {
      if (!seen(j)) continue;
      final c = pose[j];
      canvas.drawCircle(c, unit * 1.2, dot..color = Colors.white);
      canvas.drawCircle(c, unit * 0.8, dot..color = faultJoints.contains(j) ? fault : good);
    }
    for (var i = 0; i < markers.length; i++) {
      final j = markers[i];
      if (j == null || !seen(j)) continue;
      _marker(
        canvas,
        pose[j] + Offset(unit * 3.2, -unit * 3.2),
        '${i + 1}',
        markerColors[i % markerColors.length],
        unit,
      );
    }
  }

  void _marker(Canvas canvas, Offset at, String text, Color color, double unit) {
    final r = unit * 2.4;
    canvas.drawCircle(at, r, Paint()..color = color);
    canvas.drawCircle(
      at,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = unit * 0.3
        ..color = Colors.black.withValues(alpha: 0.5),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: Colors.black, fontSize: r * 1.25, fontWeight: FontWeight.w800, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  void _trail(Canvas canvas, double unit) {
    if (frame >= series.pointAt.length) return;
    final now = series.times[frame];
    final paint = Paint()..color = trail;
    for (var i = frame; i >= 0 && now - series.times[i] <= _trailLength; i -= 2) {
      final p = series.pointAt[i];
      if (p == null) continue;
      final age = (now - series.times[i]).inMilliseconds / _trailLength.inMilliseconds;
      paint.color = trail.withValues(alpha: (1 - age).clamp(0.15, 1.0));
      canvas.drawCircle(p, unit * (i == frame ? 1.6 : 0.7), paint);
    }
  }

  void _guideLine(Canvas canvas, Size size, double unit) {
    final y = series.referenceY, x = series.referenceX;
    if (y == null && x == null) return;
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.75);
    final step = unit * 2.2;
    if (y != null) {
      for (var px = 0.0; px < size.width; px += step) {
        canvas.drawCircle(Offset(px, y), unit * 0.35, paint);
      }
    } else {
      for (var py = 0.0; py < size.height; py += step) {
        canvas.drawCircle(Offset(x!, py), unit * 0.35, paint);
      }
    }
    final label = lineLabel;
    if (label == null) return;
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: Colors.white,
          fontSize: unit * 3,
          fontWeight: FontWeight.w600,
          shadows: const [Shadow(blurRadius: 4)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final at = y != null
        ? Offset(unit * 2, y - tp.height - unit)
        : Offset(math.min(x! + unit, size.width - tp.width - unit), size.height - tp.height - unit * 2);
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(BreakdownOverlayPainter old) =>
      old.frame != frame || old.series != series || old.faultJoints != faultJoints || old.good != good;
}
