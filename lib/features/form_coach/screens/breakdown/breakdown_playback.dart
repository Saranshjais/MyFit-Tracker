import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

/// Plays the analysed video. Replaced in tests.
abstract class BreakdownPlayback {
  ValueListenable<Duration> get position;
  ValueListenable<bool> get playing;
  Duration get duration;
  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration t);
  Future<void> setSpeed(double speed);
  Widget buildVideo();
  Future<void> dispose();
}

class VideoBreakdownPlayback implements BreakdownPlayback {
  VideoBreakdownPlayback(String path) : _controller = VideoPlayerController.file(File(path));
  final VideoPlayerController _controller;

  @override
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);
  @override
  final ValueNotifier<bool> playing = ValueNotifier(false);

  // The player reports its position only now and then; in between it is
  // estimated from the clock so the joint lines move smoothly.
  final _clock = Stopwatch()..start();
  Duration _reported = Duration.zero;
  Duration _reportedAt = Duration.zero;
  double _speed = 1;
  Timer? _ticker;

  void _sync() {
    final v = _controller.value;
    _reported = v.position;
    _reportedAt = _clock.elapsed;
    playing.value = v.isPlaying;
    if (v.isPlaying) {
      _ticker ??= Timer.periodic(const Duration(milliseconds: 16), (_) => _tick());
    } else {
      _ticker?.cancel();
      _ticker = null;
      position.value = v.position;
    }
  }

  void _tick() {
    final d = duration;
    var t = _reported + (_clock.elapsed - _reportedAt) * _speed;
    if (d > Duration.zero && t > d) t = d;
    position.value = t;
  }

  @override
  Duration get duration => _controller.value.duration;

  @override
  Future<void> initialize() async {
    await _controller.initialize();
    await _controller.setLooping(true);
    _controller.addListener(_sync);
  }

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> seek(Duration t) async {
    await _controller.seekTo(t);
    _reported = t;
    _reportedAt = _clock.elapsed;
    position.value = t;
  }

  @override
  Future<void> setSpeed(double speed) async {
    _speed = speed;
    await _controller.setPlaybackSpeed(speed);
  }

  @override
  Widget buildVideo() => VideoPlayer(_controller);

  @override
  Future<void> dispose() async {
    _ticker?.cancel();
    _controller.removeListener(_sync);
    await _controller.dispose();
    position.dispose();
    playing.dispose();
  }
}

final breakdownPlaybackFactoryProvider = Provider<BreakdownPlayback Function(String path)>(
  (ref) => VideoBreakdownPlayback.new,
);
