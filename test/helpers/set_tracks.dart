import 'dart:math' as math;

import 'package:myfit_tracker/features/form_coach/analysis/pose_track.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';

import 'pose_bodies.dart';

/// A pose track from one body per frame (null = nobody found), [gap] apart.
PoseTrack trackOf(List<Map<Joint, Landmark>?> bodies, {Duration gap = poseFrameGap}) => PoseTrack(
  frames: [
    for (var i = 0; i < bodies.length; i++)
      TrackFrame(
        gap * i,
        bodies[i] == null ? null : PoseFrame(landmarks: bodies[i]!, imageSize: poseImageSize, time: gap * i),
      ),
  ],
  imageSize: poseImageSize,
);

/// One curl in [curlTrack]. Times in seconds; [topForearm] is the forearm
/// angle at the top (elbow angle = 180 − forearm); [torsoAtTop] is the torso
/// lean reached at the top of the rep.
class CurlRep {
  const CurlRep({this.liftS = 1, this.squeezeS = 0.3, this.lowerS = 2, this.topForearm = 140, this.torsoAtTop = 5});
  final double liftS;
  final double squeezeS;
  final double lowerS;
  final double topForearm;
  final double torsoAtTop;
}

/// Bodies for a set of curls seen side-on at about 30 frames a second, with
/// [restS] seconds standing still before, between and after the reps.
List<Map<Joint, Landmark>> curlBodies({
  required List<CurlRep> reps,
  double restS = 0.6,
  double torso = 5,
  double fps = 1000 / 33,
}) {
  int frames(double s) => math.max(1, (s * fps).round());
  double ease(double f) => (1 - math.cos(math.pi * f)) / 2;
  final out = <Map<Joint, Landmark>>[];
  void hold(double s, double forearm, double lean) {
    for (var i = 0; i < frames(s); i++) {
      out.add(sideBody(forearm: forearm, torso: lean));
    }
  }

  void move(double s, CurlRep r, {required bool up}) {
    final n = frames(s);
    for (var i = 1; i <= n; i++) {
      final f = ease(i / n);
      final progress = up ? f : 1 - f;
      out.add(sideBody(forearm: r.topForearm * progress, torso: torso + (r.torsoAtTop - torso) * progress));
    }
  }

  hold(restS, 0, torso);
  for (final r in reps) {
    move(r.liftS, r, up: true);
    hold(r.squeezeS, r.topForearm, r.torsoAtTop);
    move(r.lowerS, r, up: false);
    hold(restS, 0, torso);
  }
  return out;
}

/// A pose track of [curlBodies].
PoseTrack curlTrack({required List<CurlRep> reps, double restS = 0.6, double torso = 5}) =>
    trackOf(curlBodies(reps: reps, restS: restS, torso: torso));

/// Bodies for [reps] reps of any movement: [body] gives the pose at progress
/// `f` (0 = start position, 1 = deepest or highest point). Smooth moves, with
/// holds at the top and rests between reps, at about 30 frames a second.
List<Map<Joint, Landmark>> repBodies(
  Map<Joint, Landmark> Function(double f) body, {
  int reps = 3,
  double liftS = 1,
  double holdS = 0.3,
  double lowerS = 2,
  double restS = 0.6,
  List<double>? depths,
}) {
  const fps = 1000 / 33;
  int frames(double s) => math.max(1, (s * fps).round());
  double ease(double f) => (1 - math.cos(math.pi * f)) / 2;
  final out = <Map<Joint, Landmark>>[];
  for (var i = 0; i < frames(restS); i++) {
    out.add(body(0));
  }
  for (var r = 0; r < reps; r++) {
    final depth = depths == null ? 1.0 : depths[r];
    for (var i = 1; i <= frames(liftS); i++) {
      out.add(body(depth * ease(i / frames(liftS))));
    }
    for (var i = 0; i < frames(holdS); i++) {
      out.add(body(depth));
    }
    for (var i = 1; i <= frames(lowerS); i++) {
      out.add(body(depth * (1 - ease(i / frames(lowerS)))));
    }
    for (var i = 0; i < frames(restS); i++) {
      out.add(body(0));
    }
  }
  return out;
}

/// The same body with some joints hidden (likelihood 0).
Map<Joint, Landmark> hide(Map<Joint, Landmark> body, Set<Joint> joints) => {
  for (final e in body.entries)
    e.key: joints.contains(e.key) ? Landmark(e.value.x, e.value.y, z: e.value.z, likelihood: 0) : e.value,
};

/// Facing the phone with both forearms raised by [forearm] degrees (a curl
/// seen from the front).
Map<Joint, Landmark> frontCurlBody(double forearm) {
  final base = frontBody();
  final out = Map.of(base);
  for (final (s, dir) in [(SideJoints.left, 1.0), (SideJoints.right, -1.0)]) {
    final elbow = base[s.elbow]!;
    final rad = forearm * math.pi / 180;
    out[s.wrist] = Landmark(elbow.x + dir * 20 * math.sin(rad), elbow.y + 110 * math.cos(rad));
  }
  return out;
}
