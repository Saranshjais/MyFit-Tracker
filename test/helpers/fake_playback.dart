import 'package:flutter/material.dart';
import 'package:myfit_tracker/features/form_coach/screens/breakdown/breakdown_playback.dart';

/// Plays nothing; the test moves [position] itself.
class FakePlayback implements BreakdownPlayback {
  FakePlayback(this.duration);
  @override
  final Duration duration;
  @override
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);
  @override
  final ValueNotifier<bool> playing = ValueNotifier(false);
  final seeks = <Duration>[];
  double speed = 1;

  @override
  Future<void> initialize() async {}
  @override
  Future<void> play() async => playing.value = true;
  @override
  Future<void> pause() async => playing.value = false;
  @override
  Future<void> seek(Duration t) async {
    seeks.add(t);
    position.value = t;
  }

  @override
  Future<void> setSpeed(double s) async => speed = s;
  @override
  Widget buildVideo() => const ColoredBox(color: Color(0xFF333333));
  @override
  Future<void> dispose() async {}
}
