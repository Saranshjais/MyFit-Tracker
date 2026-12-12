import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../analysis/set_analysis.dart';

/// The tracked point's height through the whole set, with a band per rep,
/// the lowering phase in its own colour, a playhead that follows the video
/// and the speed underneath. Tap or drag to jump the video.
class HeightGraph extends StatelessWidget {
  const HeightGraph({
    super.key,
    required this.analysis,
    required this.position,
    required this.onSeek,
    required this.rise,
    required this.lower,
    required this.grid,
    required this.text,
  });

  final SetAnalysis analysis;
  final Duration position;
  final ValueChanged<Duration> onSeek;
  final Color rise;
  final Color lower;
  final Color grid;
  final Color text;

  @override
  Widget build(BuildContext context) {
    final series = analysis.series!;
    return LayoutBuilder(
      builder: (context, box) {
        Duration at(double dx) {
          if (series.times.isEmpty) return Duration.zero;
          final f = (dx / box.maxWidth).clamp(0.0, 1.0);
          final start = series.times.first, end = series.times.last;
          return start + (end - start) * f;
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => onSeek(at(d.localPosition.dx)),
          onHorizontalDragUpdate: (d) => onSeek(at(d.localPosition.dx)),
          child: CustomPaint(
            size: Size(box.maxWidth, 110),
            painter: _HeightGraphPainter(
              analysis: analysis,
              position: position,
              rise: rise,
              lower: lower,
              grid: grid,
              text: text,
            ),
          ),
        );
      },
    );
  }
}

class _HeightGraphPainter extends CustomPainter {
  _HeightGraphPainter({
    required this.analysis,
    required this.position,
    required this.rise,
    required this.lower,
    required this.grid,
    required this.text,
  });

  final SetAnalysis analysis;
  final Duration position;
  final Color rise;
  final Color lower;
  final Color grid;
  final Color text;

  static const _speedHeight = 16.0;
  static const _labelHeight = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final s = analysis.series!;
    if (s.times.length < 2) return;
    final t0 = s.times.first, t1 = s.times.last;
    final span = math.max(1, (t1 - t0).inMicroseconds);
    double x(Duration t) => size.width * (t - t0).inMicroseconds / span;
    final top = _labelHeight, bottom = size.height - _speedHeight - 4;
    final heights = s.pointHeight.whereType<double>();
    final maxH = heights.isEmpty ? 1.0 : math.max(1.0, heights.reduce(math.max));
    double y(double h) => bottom - (bottom - top) * (h / maxH).clamp(0.0, 1.0);

    // Rep (or block) bands with their numbers.
    final band = Paint()..color = grid.withValues(alpha: 0.35);
    for (var k = 0; k < analysis.reps.length; k++) {
      final r = analysis.reps[k];
      final left = x(r.start), right = x(r.end);
      if (k.isEven) canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), band);
      _label(canvas, '${r.number}', Offset(left + 3, 0));
    }
    // Axis lines.
    final axis = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, bottom), Offset(size.width, bottom), axis);

    // The height line: lowering in its own colour.
    final eccentric = analysis.eccentric;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < s.times.length; i++) {
      final a = s.pointHeight[i - 1], b = s.pointHeight[i];
      if (a == null || b == null) continue;
      final lowering = eccentric != null && s.phaseAt[i] == eccentric;
      stroke.color = lowering ? lower : rise;
      canvas.drawLine(Offset(x(s.times[i - 1]), y(a)), Offset(x(s.times[i]), y(b)), stroke);
    }

    // Speed strip: rising and lowering bars.
    final speeds = s.speed.whereType<double>();
    if (speeds.isNotEmpty) {
      final maxV = math.max(0.1, speeds.reduce(math.max));
      final bar = Paint();
      for (var i = 0; i < s.times.length; i += 2) {
        final v = s.speed[i];
        if (v == null) continue;
        final h = _speedHeight * (v / maxV).clamp(0.0, 1.0);
        final lowering = eccentric != null ? s.phaseAt[i] == eccentric : !s.rising[i];
        bar.color = (lowering ? lower : rise).withValues(alpha: 0.7);
        final px = x(s.times[i]);
        canvas.drawRect(Rect.fromLTRB(px, size.height - h, px + 1.5, size.height), bar);
      }
    }

    // Playhead.
    final px = x(position < t0 ? t0 : (position > t1 ? t1 : position));
    canvas.drawLine(
      Offset(px, top),
      Offset(px, size.height),
      Paint()
        ..color = text
        ..strokeWidth = 1.2,
    );
    final frame = s.frameAt(position);
    final h = s.pointHeight[frame];
    if (h != null) {
      final c = Offset(px, y(h));
      canvas.drawCircle(c, 5, Paint()..color = rise);
      canvas.drawCircle(
        c,
        5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = text,
      );
    }
  }

  void _label(Canvas canvas, String s, Offset at) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: text.withValues(alpha: 0.7), fontSize: 10, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_HeightGraphPainter old) =>
      old.position != position || old.analysis != analysis || old.rise != rise || old.text != text;
}
