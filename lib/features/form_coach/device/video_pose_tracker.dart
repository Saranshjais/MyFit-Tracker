import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../analysis/pose_track.dart';
import '../engine/pose.dart';
import 'pose_camera.dart';
import 'video_frames.dart';

/// Best: every frame with the accurate model. Faster: every second frame
/// with the lighter model.
enum TrackAccuracy { best, faster }

/// Finds the body in one decoded frame.
abstract class PoseFrameDetector {
  Future<PoseFrame?> detect(VideoFrame f, VideoInfo info, FrameFormat format);
  Future<void> close();
}

/// ML Kit body tracking on video frames, on the phone.
class MlKitFrameDetector implements PoseFrameDetector {
  MlKitFrameDetector(TrackAccuracy accuracy)
    : _detector = PoseDetector(
        options: PoseDetectorOptions(
          model: accuracy == TrackAccuracy.best ? PoseDetectionModel.accurate : PoseDetectionModel.base,
          mode: PoseDetectionMode.stream,
        ),
      );
  final PoseDetector _detector;

  @override
  Future<PoseFrame?> detect(VideoFrame f, VideoInfo info, FrameFormat format) async {
    final input = InputImage.fromBytes(
      bytes: f.bytes,
      metadata: InputImageMetadata(
        size: Size(info.width.toDouble(), info.height.toDouble()),
        rotation: InputImageRotationValue.fromRawValue(info.rotation) ?? InputImageRotation.rotation0deg,
        format: format == FrameFormat.nv21 ? InputImageFormat.nv21 : InputImageFormat.bgra8888,
        bytesPerRow: f.bytesPerRow,
      ),
    );
    final poses = await _detector.processImage(input);
    return poses.isEmpty ? null : toPoseFrame(poses.first, uprightSize(info), f.time);
  }

  @override
  Future<void> close() => _detector.close();
}

/// Tracking was stopped by the user.
class TrackingCancelled implements Exception {}

/// Reads a whole video and finds the body in each frame.
class VideoPoseTracker {
  VideoPoseTracker({
    required VideoFrameSource Function() source,
    required PoseFrameDetector Function(TrackAccuracy accuracy) detector,
  }) : _source = source,
       _detector = detector;

  final VideoFrameSource Function() _source;
  final PoseFrameDetector Function(TrackAccuracy) _detector;

  /// Longest video accepted, to keep the wait reasonable.
  static const maxDuration = Duration(minutes: 3);

  /// Frames asked for at a time, so only a few are in memory at once.
  static const batch = 8;

  Future<PoseTrack> track(
    String path, {
    required TrackAccuracy accuracy,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final source = _source();
    final detector = _detector(accuracy);
    try {
      final step = accuracy == TrackAccuracy.best ? 1 : 2;
      final info = await source.open(path, step: step);
      if (info.duration > maxDuration) throw const VideoReadException('Pick a video under 3 minutes.');
      var total = math.max(1, (info.frameCount / step).ceil());
      final frames = <TrackFrame>[];
      onProgress?.call(0, total);
      while (true) {
        if (isCancelled?.call() ?? false) throw TrackingCancelled();
        final got = await source.next(batch);
        if (got.isEmpty) break;
        for (final f in got) {
          if (isCancelled?.call() ?? false) throw TrackingCancelled();
          frames.add(TrackFrame(f.time, await detector.detect(f, info, source.format)));
          // The frame count is an estimate on some phones.
          total = math.max(total, frames.length);
          onProgress?.call(frames.length, total);
        }
      }
      if (frames.isEmpty) throw const VideoReadException('No frames could be read from this video.');
      onProgress?.call(frames.length, frames.length);
      return PoseTrack(frames: frames, imageSize: uprightSize(info));
    } finally {
      await source.close();
      await detector.close();
    }
  }
}

final videoPoseTrackerProvider = Provider<VideoPoseTracker>(
  (ref) => VideoPoseTracker(source: ChannelVideoFrameSource.new, detector: MlKitFrameDetector.new),
);
