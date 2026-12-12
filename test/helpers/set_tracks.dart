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
List<Map<Joint, Landmark>> curlBodies({required List<CurlRep> reps, double restS = 0.6, double torso = 5}) {
  const fps = 1000 / 33;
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
