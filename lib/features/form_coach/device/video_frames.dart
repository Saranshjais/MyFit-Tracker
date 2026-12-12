import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What a video file holds, as the frame reader decodes it.
@immutable
class VideoInfo {
  const VideoInfo({
    required this.width,
    required this.height,
    required this.rotation,
    required this.duration,
    required this.frameCount,
    required this.fps,
  });

  /// Size of the decoded frames before turning upright (after any
  /// downscaling).
  final int width;
  final int height;

  /// Clockwise degrees (0, 90, 180, 270) to turn a frame upright.
  final int rotation;
  final Duration duration;

  /// Frames in the video (an estimate on some phones).
  final int frameCount;
  final double fps;
}

/// Size of a frame once turned upright.
Size uprightSize(VideoInfo info) => info.rotation == 90 || info.rotation == 270
    ? Size(info.height.toDouble(), info.width.toDouble())
    : Size(info.width.toDouble(), info.height.toDouble());

/// Pixel layout of decoded frames.
enum FrameFormat { nv21, bgra8888 }

/// One decoded frame.
@immutable
class VideoFrame {
  const VideoFrame({required this.time, required this.bytes, required this.bytesPerRow});
  final Duration time;
  final Uint8List bytes;
  final int bytesPerRow;
}

class VideoReadException implements Exception {
  const VideoReadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Decodes a video file frame by frame on the phone.
abstract class VideoFrameSource {
  /// Opens [path], keeping every [step]th frame.
  Future<VideoInfo> open(String path, {required int step});

  /// Up to [max] next frames; empty at the end of the video.
  Future<List<VideoFrame>> next(int max);
  FrameFormat get format;
  Future<void> close();
}

/// Frames from the platform's video decoder (Android for now).
class ChannelVideoFrameSource implements VideoFrameSource {
  static const _channel = MethodChannel('myfit/video_frames');

  @override
  FrameFormat get format => !kIsWeb && Platform.isIOS ? FrameFormat.bgra8888 : FrameFormat.nv21;

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw VideoReadException('This video could not be read (${e.message ?? e.code}). Try another video.');
    } on MissingPluginException {
      throw const VideoReadException('Analysing videos works on Android for now.');
    }
  }

  @override
  Future<VideoInfo> open(String path, {required int step}) async {
    final m = await _call<Map<Object?, Object?>>('open', {'path': path, 'step': step});
    if (m == null) throw const VideoReadException('This video could not be read. Try another video.');
    final fps = (m['fps'] as num?)?.toDouble() ?? 30;
    final duration = Duration(microseconds: (m['durationUs'] as num?)?.toInt() ?? 0);
    return VideoInfo(
      width: (m['width'] as num).toInt(),
      height: (m['height'] as num).toInt(),
      rotation: (m['rotation'] as num?)?.toInt() ?? 0,
      duration: duration,
      frameCount: (m['frameCount'] as num?)?.toInt() ?? (duration.inMilliseconds * fps / 1000).round(),
      fps: fps,
    );
  }

  @override
  Future<List<VideoFrame>> next(int max) async {
    final list = await _call<List<Object?>>('next', {'max': max}) ?? const [];
    return [
      for (final f in list.cast<Map<Object?, Object?>>())
        VideoFrame(
          time: Duration(microseconds: (f['timeUs'] as num).toInt()),
          bytes: f['bytes'] as Uint8List,
          bytesPerRow: (f['bytesPerRow'] as num).toInt(),
        ),
    ];
  }

  @override
  Future<void> close() async {
    try {
      await _channel.invokeMethod<void>('close');
    } on MissingPluginException {
      // Nothing was opened.
    } on PlatformException {
      // Already closed.
    }
  }
}
