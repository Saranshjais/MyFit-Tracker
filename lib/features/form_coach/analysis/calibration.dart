import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../engine/pose.dart';
import '../engine/pose_view.dart';
import 'pose_track.dart';

/// Body segments with their usual share of standing height (Drillis and
/// Contini). Their lengths don't depend on posture, so the scale works when
/// the person never stands up straight (bench, plank, rows).
const _segments = <(JointRole, JointRole, double)>[
  (JointRole.hip, JointRole.knee, 0.245),
  (JointRole.knee, JointRole.ankle, 0.246),
  (JointRole.shoulder, JointRole.elbow, 0.186),
  (JointRole.elbow, JointRole.wrist, 0.146),
  (JointRole.shoulder, JointRole.hip, 0.288),
];

/// Turns pixels into centimetres for one video, from the person's height.
/// Right for movements in the person's own plane while the phone stays still.
@immutable
class Calibration {
  const Calibration(this.cmPerPixel);
  final double cmPerPixel;

  double cm(double px) => px * cmPerPixel;

  /// Null without a plausible [heightCm] (100–250 cm) or when fewer than two
  /// segments are ever seen. Segments are measured on the [near] side, or on
  /// both sides when [bothSides] (facing the phone). Each one's 95th
  /// percentile length is used: turning away only makes a segment look
  /// shorter, while the top few frames may be detector slips.
  static Calibration? fromTrack(PoseTrack t, double? heightCm, {required BodySide near, bool bothSides = false}) {
    if (heightCm == null || heightCm < 100 || heightCm > 250) return null;
    final sides = bothSides ? SideJoints.both : [if (near == BodySide.left) SideJoints.left else SideJoints.right];
    final estimates = <double>[];
    for (final (a, b, share) in _segments) {
      final lengths = <double>[];
      for (final f in t.frames) {
        final pose = f.pose;
        if (pose == null) continue;
        final p = PoseView(pose);
        for (final s in sides) {
          final ja = s.role(a), jb = s.role(b);
          if (p.sees(ja) && p.sees(jb)) lengths.add((p[ja] - p[jb]).distance);
        }
      }
      if (lengths.isEmpty) continue;
      lengths.sort();
      final p95 = lengths[math.min(lengths.length - 1, (lengths.length * 0.95).floor())];
      if (p95 > 0) estimates.add(p95 / share);
    }
    if (estimates.length < 2) return null;
    estimates.sort();
    final mid = estimates.length ~/ 2;
    final stature = estimates.length.isOdd ? estimates[mid] : (estimates[mid - 1] + estimates[mid]) / 2;
    return Calibration(heightCm / stature);
  }
}
