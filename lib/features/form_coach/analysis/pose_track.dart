import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';

import '../engine/pose.dart';
import '../engine/pose_view.dart';

/// The pose found in one video frame, or null when nobody was found.
@immutable
class TrackFrame {
  const TrackFrame(this.time, this.pose);
  final Duration time;
  final PoseFrame? pose;
}

/// The poses of a whole recorded set, frame by frame.
@immutable
class PoseTrack {
  const PoseTrack({required this.frames, required this.imageSize});
  final List<TrackFrame> frames;

  /// Upright size of the video picture; poses are in its pixels.
  final Size imageSize;

  Duration get duration => frames.isEmpty ? Duration.zero : frames.last.time - frames.first.time;
}

/// Frames further apart than this are not smoothed together.
const _smoothGap = Duration(milliseconds: 150);

/// Removes detector jitter without delaying the movement: for each joint, a
/// centred median of seven frames (drops the detector putting a joint
/// somewhere wrong for up to three frames, e.g. a weight hiding the wrist)
/// and then a centred mean of five (evens out the rest). Windows stay
/// symmetric, so a steady movement isn't shifted, and only use frames where
/// the joint is seen.
PoseTrack smoothTrack(PoseTrack raw) {
  final n = raw.frames.length;
  // Windows are sized in time, so 60 fps video gets the same smoothing as
  // 30 fps: a median over about 0.2 s and a mean over about 0.13 s.
  final frame = typicalFrameSeconds(raw.frames.map((f) => f.time).toList());
  final medianHalf = math.max(1, (0.1 / frame).round());
  final meanHalf = math.max(1, (0.066 / frame).round());
  final out = [for (final f in raw.frames) f.pose == null ? null : Map<Joint, Landmark>.of(f.pose!.landmarks)];
  for (final joint in Joint.values) {
    // Frames where this joint is seen well.
    final idx = <int>[];
    for (var i = 0; i < n; i++) {
      final l = raw.frames[i].pose?.landmarks[joint];
      if (l != null && l.likelihood >= 0.5) idx.add(i);
    }
    if (idx.length < 3) continue;
    final xs = [for (final i in idx) raw.frames[i].pose!.landmarks[joint]!.x];
    final ys = [for (final i in idx) raw.frames[i].pose!.landmarks[joint]!.y];
    final times = [for (final i in idx) raw.frames[i].time];

    List<double> pass(List<double> v, double Function(List<double>) combine, int half) => [
      for (var k = 0; k < v.length; k++) combine(_window(v, times, k, half)),
    ];
    final mx = pass(pass(xs, _median, medianHalf), _mean, meanHalf);
    final my = pass(pass(ys, _median, medianHalf), _mean, meanHalf);
    for (var k = 0; k < idx.length; k++) {
      final l = out[idx[k]]![joint]!;
      out[idx[k]]![joint] = Landmark(mx[k], my[k], z: l.z, likelihood: l.likelihood);
    }
  }
  return PoseTrack(
    frames: [
      for (var i = 0; i < n; i++)
        TrackFrame(
          raw.frames[i].time,
          out[i] == null
              ? null
              : PoseFrame(landmarks: out[i]!, imageSize: raw.frames[i].pose!.imageSize, time: raw.frames[i].time),
        ),
    ],
    imageSize: raw.imageSize,
  );
}

/// Up to [maxHalf] neighbours on each side of [k], the same number on both
/// sides, and none across a gap in time.
List<double> _window(List<double> v, List<Duration> times, int k, int maxHalf) {
  var half = 0;
  while (half < maxHalf &&
      k - half - 1 >= 0 &&
      k + half + 1 < v.length &&
      times[k] - times[k - half - 1] <= _smoothGap * (half + 1) &&
      times[k + half + 1] - times[k] <= _smoothGap * (half + 1)) {
    half++;
  }
  return v.sublist(k - half, k + half + 1);
}

double _median(List<double> v) {
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

double _mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;

/// How the phone saw the person through most of the set, and which side was
/// nearer. Null when no frame shows enough of the body.
({CameraView view, BodySide near})? decideView(PoseTrack t) {
  var side = 0, front = 0, left = 0, right = 0;
  const core = [Joint.leftShoulder, Joint.rightShoulder, Joint.leftHip, Joint.rightHip];
  for (final f in t.frames) {
    final pose = f.pose;
    if (pose == null) continue;
    final p = PoseView(pose);
    if (core.where((j) => p.likelihood(j) >= 0.5).length < 2) continue;
    if (p.shoulderWidth < 0.45) {
      side++;
    } else {
      front++;
    }
    if (p.naturalNear.side == BodySide.left) {
      left++;
    } else {
      right++;
    }
  }
  if (side + front == 0) return null;
  return (
    view: side >= front ? CameraView.side : CameraView.front,
    near: left >= right ? BodySide.left : BodySide.right,
  );
}

/// The usual time between frames, in seconds (1/30 when unknown).
double typicalFrameSeconds(List<Duration> times) {
  final gaps = [
    for (var i = 1; i < times.length; i++)
      if (times[i] > times[i - 1]) (times[i] - times[i - 1]).inMicroseconds / 1e6,
  ]..sort();
  return gaps.isEmpty ? 1 / 30 : gaps[gaps.length ~/ 2];
}
