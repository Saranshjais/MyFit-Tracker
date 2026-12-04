import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Records the coach screen (camera, joint lines, fixes and the coach's
/// voice) into a video on the phone, using Android's screen recording.
/// Android asks for permission every time a recording starts.
abstract class ScreenRecorder {
  /// Starts recording. Returns null when recording started, otherwise a
  /// message for the user.
  Future<String?> start({required bool withSound});

  /// Stops and returns the video file, or null when nothing was recorded.
  Future<String?> stop();

  /// Called when recording ends without [stop], e.g. from Android's own
  /// "stop sharing" control.
  set onStoppedElsewhere(void Function(String? path)? callback);

  /// Keeps the screen awake while coaching.
  Future<void> keepScreenOn(bool on);
}

class DeviceScreenRecorder implements ScreenRecorder {
  DeviceScreenRecorder() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopped') _stoppedElsewhere?.call(call.arguments as String?);
    });
  }

  static const _channel = MethodChannel('myfit/screen_recorder');
  void Function(String? path)? _stoppedElsewhere;

  @override
  set onStoppedElsewhere(void Function(String? path)? callback) => _stoppedElsewhere = callback;

  @override
  Future<String?> start({required bool withSound}) async {
    try {
      return await _channel.invokeMethod<String>('start', {'audio': withSound});
    } on PlatformException catch (e) {
      return 'Recording could not start: ${e.message ?? e.code}';
    } on MissingPluginException {
      return 'Recording is not available on this device.';
    }
  }

  @override
  Future<String?> stop() async {
    try {
      return await _channel.invokeMethod<String>('stop');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> keepScreenOn(bool on) async {
    try {
      await _channel.invokeMethod<void>('keepScreenOn', {'on': on});
    } on MissingPluginException {
      // Not available (tests, other platforms).
    }
  }
}

final screenRecorderProvider = Provider<ScreenRecorder>((ref) => DeviceScreenRecorder());
