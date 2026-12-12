import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/device/video_frames.dart';
import 'package:myfit_tracker/features/form_coach/device/video_pose_tracker.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';

import '../../helpers/pose_bodies.dart';

class FakeFrameSource implements VideoFrameSource {
  FakeFrameSource({this.frames = 30, this.width = 1280, this.height = 720, this.rotation = 0, Duration? duration})
    : duration = duration ?? Duration(milliseconds: 33 * frames);
  final int frames;
  final int width;
  final int height;
  final int rotation;
  final Duration duration;

  int? openedStep;
  final asked = <int>[];
  var served = 0;
  var closed = false;

  @override
  FrameFormat get format => FrameFormat.nv21;

  @override
  Future<VideoInfo> open(String path, {required int step}) async {
    openedStep = step;
    return VideoInfo(width: width, height: height, rotation: rotation, duration: duration, frameCount: frames, fps: 30);
  }

  @override
  Future<List<VideoFrame>> next(int max) async {
    asked.add(max);
    final step = openedStep ?? 1;
    final out = <VideoFrame>[];
    while (out.length < max && served < frames) {
      if (served % step == 0) {
        out.add(
          VideoFrame(
            time: Duration(milliseconds: 33 * served),
            bytes: Uint8List(4),
            bytesPerRow: width,
          ),
        );
      }
      served++;
    }
    return out;
  }

  @override
  Future<void> close() async => closed = true;
}

class FakeDetector implements PoseFrameDetector {
  final infos = <VideoInfo>[];
  var detected = 0;
  var closed = false;

  @override
  Future<PoseFrame?> detect(VideoFrame f, VideoInfo info, FrameFormat format) async {
    infos.add(info);
    detected++;
    return PoseFrame(landmarks: sideBody(), imageSize: uprightSize(info), time: f.time);
  }

  @override
  Future<void> close() async => closed = true;
}

void main() {
  late FakeFrameSource source;
  late FakeDetector detector;
  VideoPoseTracker tracker() => VideoPoseTracker(source: () => source, detector: (_) => detector);

  setUp(() {
    source = FakeFrameSource();
    detector = FakeDetector();
  });

  test('tracker turns frames into a pose track', () async {
    final track = await tracker().track('x.mp4', accuracy: TrackAccuracy.best);
    expect(track.frames, hasLength(30));
    expect(track.frames[10].time, const Duration(milliseconds: 330));
    expect(track.frames[10].pose, isNotNull);
    expect(track.imageSize, const Size(1280, 720));
    expect(source.openedStep, 1);
    expect(source.closed && detector.closed, isTrue);
  });

  test('tracker swaps size for rotated video', () async {
    source = FakeFrameSource(rotation: 90);
    final track = await tracker().track('x.mp4', accuracy: TrackAccuracy.best);
    expect(track.imageSize, const Size(720, 1280));
    expect(detector.infos.first.rotation, 90);
  });

  test('faster asks for every second frame', () async {
    final track = await tracker().track('x.mp4', accuracy: TrackAccuracy.faster);
    expect(source.openedStep, 2);
    expect(track.frames, hasLength(15));
  });

  test('tracker pulls in batches and can be cancelled', () async {
    source = FakeFrameSource(frames: 5400, duration: const Duration(minutes: 2));
    await expectLater(
      tracker().track('x.mp4', accuracy: TrackAccuracy.best, isCancelled: () => detector.detected >= 20),
      throwsA(isA<TrackingCancelled>()),
    );
    expect(source.asked.every((n) => n <= 8), isTrue);
    expect(source.served, lessThan(40));
    expect(source.closed, isTrue);
    expect(detector.closed, isTrue);
  });

  test('progress counts up to the total', () async {
    final calls = <(int, int)>[];
    await tracker().track('x.mp4', accuracy: TrackAccuracy.best, onProgress: (d, t) => calls.add((d, t)));
    for (var i = 1; i < calls.length; i++) {
      expect(calls[i].$1, greaterThanOrEqualTo(calls[i - 1].$1));
    }
    expect(calls.last, (30, 30));
  });

  test('too long videos are refused', () async {
    source = FakeFrameSource(duration: const Duration(minutes: 3, seconds: 1));
    await expectLater(
      tracker().track('x.mp4', accuracy: TrackAccuracy.best),
      throwsA(isA<VideoReadException>().having((e) => e.message, 'message', 'Pick a video under 3 minutes.')),
    );
    expect(source.closed, isTrue);
  });
}
