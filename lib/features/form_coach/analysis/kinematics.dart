import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../engine/analysis_profile.dart';
import '../engine/pose_view.dart';
import 'pose_track.dart';
import 'set_analysis.dart';

/// Where the tracked point is, how high and how fast, frame by frame.
class PointMotion {
  PointMotion({
    required this.at,
    required this.height,
    required this.heightUnit,
    required this.speed,
    required this.rising,
  });

  /// Picture position, or null when the point isn't seen.
  final List<Offset?> at;

  /// Height above the lowest point of the set: centimetres when the scale is
  /// known, else a share of the torso.
  final List<double?> height;
  final DisplayUnit heightUnit;

  /// Metres per second, or null without the scale.
  final List<double?> speed;

  /// Moving up the screen.
  final List<bool> rising;
}

/// Follows [point] through the set.
PointMotion trackPoint(
  List<PoseView?> poses,
  List<Duration> times,
  TrackedPoint point, {
  required double? cmPerPixel,
  required double typicalTorsoPx,
}) {
  final at = <Offset?>[
    for (final p in poses)
      if (p == null || !point.joints(p).every(p.sees)) null else point.at(p),
  ];
  final ys = at.whereType<Offset>().map((o) => o.dy);
  final lowest = ys.isEmpty ? 0.0 : ys.reduce(math.max);
  final unit = cmPerPixel == null ? DisplayUnit.torsoPercent : DisplayUnit.cm;
  final height = [
    for (final o in at)
      if (o == null)
        null
      else if (cmPerPixel != null)
        (lowest - o.dy) * cmPerPixel
      else
        (lowest - o.dy) / typicalTorsoPx * 100,
  ];
  // Speed over about ±65 ms, then a median over the same span, so a
  // detector slip of a frame or two can't pass for a fast rep. Sized in time
  // so 60 fps video is treated like 30 fps.
  final k = math.max(1, (0.066 / typicalFrameSeconds(times)).round());
  final raw = <double?>[];
  final rising = <bool>[];
  for (var i = 0; i < at.length; i++) {
    var a = i, b = i;
    while (a > 0 && i - a < k && at[a - 1] != null) {
      a--;
    }
    while (b < at.length - 1 && b - i < k && at[b + 1] != null) {
      b++;
    }
    final pa = at[a], pb = at[b];
    final dt = (times[b] - times[a]).inMicroseconds / 1e6;
    if (pa == null || pb == null || dt <= 0 || at[i] == null || a == b) {
      raw.add(null);
      rising.add(false);
      continue;
    }
    final v = (pb - pa) / dt;
    raw.add(cmPerPixel == null ? null : v.distance * cmPerPixel / 100);
    rising.add(v.dy < 0);
  }
  final speed = [
    for (var i = 0; i < raw.length; i++)
      () {
        if (raw[i] == null) return null;
        final w = [for (var j = math.max(0, i - 2); j <= math.min(raw.length - 1, i + 2); j++) ?raw[j]]..sort();
        return w[w.length ~/ 2];
      }(),
  ];
  return PointMotion(at: at, height: height, heightUnit: unit, speed: speed, rising: rising);
}

/// Highest speed in frames `[from, to)`.
double? peakSpeed(List<double?> speed, int from, int to) {
  double? best;
  for (var i = from; i < to && i < speed.length; i++) {
    final s = speed[i];
    if (s != null && (best == null || s > best)) best = s;
  }
  return best;
}

/// Average speed in frames `[from, to)`.
double? meanSpeed(List<double?> speed, int from, int to) {
  var sum = 0.0, n = 0;
  for (var i = from; i < to && i < speed.length; i++) {
    final s = speed[i];
    if (s == null) continue;
    sum += s;
    n++;
  }
  return n == 0 ? null : sum / n;
}
