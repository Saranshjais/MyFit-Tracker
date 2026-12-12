import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_palette.dart';
import '../../exercises/exercise.dart';
import '../../settings/app_settings.dart';
import '../programs/form_programs.dart';

/// The camera for recording a set. Replaced in tests.
abstract class SetCamera {
  Future<void> open();
  Widget buildPreview();

  /// Upright preview size, once open.
  Size? get previewSize;
  bool get canSwitch;
  Future<void> switchCamera();
  Future<void> startRecording();

  /// Stops and returns the video file's path.
  Future<String> stopRecording();
  Future<void> dispose();
}

class SetCameraException implements Exception {
  const SetCameraException(this.message);
  final String message;
  @override
  String toString() => message;
}

class DeviceSetCamera implements SetCamera {
  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  CameraLensDirection _lens = CameraLensDirection.back;

  @override
  Size? get previewSize {
    final s = _controller?.value.previewSize;
    return s == null ? null : Size(s.height, s.width);
  }

  @override
  bool get canSwitch => _cameras.map((c) => c.lensDirection).toSet().length > 1;

  @override
  Future<void> open() async {
    try {
      _cameras = await availableCameras();
    } on CameraException catch (e) {
      throw SetCameraException(_describe(e));
    }
    if (_cameras.isEmpty) throw const SetCameraException('No camera was found on this phone.');
    await _openLens();
  }

  Future<void> _openLens() async {
    final camera = _cameras.firstWhere((c) => c.lensDirection == _lens, orElse: () => _cameras.first);
    _lens = camera.lensDirection;
    final controller = CameraController(camera, ResolutionPreset.high, enableAudio: false);
    try {
      await controller.initialize();
      _controller = controller;
    } on CameraException catch (e) {
      await controller.dispose();
      throw SetCameraException(_describe(e));
    }
  }

  @override
  Widget buildPreview() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return const SizedBox.expand();
    return CameraPreview(c);
  }

  @override
  Future<void> switchCamera() async {
    if (!canSwitch) return;
    await _controller?.dispose();
    _controller = null;
    _lens = _lens == CameraLensDirection.back ? CameraLensDirection.front : CameraLensDirection.back;
    await _openLens();
  }

  @override
  Future<void> startRecording() async {
    final c = _controller;
    if (c == null) throw const SetCameraException('The camera is not ready yet.');
    try {
      await c.startVideoRecording();
    } on CameraException catch (e) {
      throw SetCameraException(_describe(e));
    }
  }

  @override
  Future<String> stopRecording() async {
    final c = _controller;
    if (c == null) throw const SetCameraException('The camera is not ready yet.');
    try {
      return (await c.stopVideoRecording()).path;
    } on CameraException catch (e) {
      throw SetCameraException(_describe(e));
    }
  }

  @override
  Future<void> dispose() async {
    final c = _controller;
    _controller = null;
    await c?.dispose();
  }

  static String _describe(CameraException e) => switch (e.code) {
    'CameraAccessDenied' || 'CameraAccessDeniedWithoutPrompt' || 'CameraAccessRestricted' =>
      'Camera permission is off. Allow the camera for MyFit Tracker in your phone settings to record a set.',
    _ => 'The camera could not be used (${e.description ?? e.code}). Close other camera apps and try again.',
  };
}

final setCameraFactoryProvider = Provider<SetCamera Function()>((ref) => DeviceSetCamera.new);

/// Records one set with a countdown, then returns the video's path.
class RecordSetScreen extends ConsumerStatefulWidget {
  const RecordSetScreen({super.key, required this.exercise});
  final Exercise exercise;

  /// Longest set recorded.
  static const maxLength = Duration(minutes: 2);

  @override
  ConsumerState<RecordSetScreen> createState() => _RecordSetScreenState();
}

enum _Stage { opening, ready, countdown, recording, saving }

class _RecordSetScreenState extends ConsumerState<RecordSetScreen> {
  late final SetCamera _camera;
  var _stage = _Stage.opening;
  var _count = 3;
  var _elapsed = Duration.zero;
  Timer? _timer;
  String? _error;

  @override
  void initState() {
    super.initState();
    _camera = ref.read(setCameraFactoryProvider)();
    _open();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _camera.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      await _camera.open();
      if (mounted) setState(() => _stage = _Stage.ready);
    } on SetCameraException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _countdown() {
    setState(() {
      _stage = _Stage.countdown;
      _count = 3;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_count > 1) {
        setState(() => _count--);
        return;
      }
      t.cancel();
      _start();
    });
  }

  Future<void> _start() async {
    try {
      await _camera.startRecording();
    } on SetCameraException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    if (!mounted) return;
    setState(() {
      _stage = _Stage.recording;
      _elapsed = Duration.zero;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _elapsed += const Duration(seconds: 1));
      if (_elapsed >= RecordSetScreen.maxLength) _stop();
    });
  }

  Future<void> _stop() async {
    if (_stage != _Stage.recording) return;
    _timer?.cancel();
    setState(() => _stage = _Stage.saving);
    try {
      final path = await _camera.stopRecording();
      if (mounted) Navigator.of(context).pop(path);
    } on SetCameraException catch (e) {
      // Back to ready, so Close and the back button work again.
      if (mounted) {
        setState(() {
          _error = e.message;
          _stage = _Stage.ready;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final language = ref.watch(settingsProvider).coachLanguage;
    final tip =
        formProgramFor(widget.exercise)?.setup.of(language) ??
        'Film side-on, about 2.5 m away, with your whole body in view and the phone still.';
    final size = _camera.previewSize ?? const Size(720, 1280);
    final mm = _elapsed.inMinutes.toString().padLeft(2, '0');
    final ss = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return PopScope(
      canPop: _stage != _Stage.recording && _stage != _Stage.saving,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (_stage != _Stage.opening && _error == null)
              Center(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(width: size.width, height: size.height, child: _camera.buildPreview()),
                ),
              ),
            if (_stage == _Stage.opening && _error == null) const Center(child: CircularProgressIndicator()),
            if (_stage == _Stage.countdown)
              Center(
                child: Text(
                  '$_count',
                  style: t.displayLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                ),
              ),
            SafeArea(
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: _stage == _Stage.recording || _stage == _Stage.saving
                            ? null
                            : () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Text(
                          widget.exercise.name,
                          style: t.titleMedium?.copyWith(color: Colors.white),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_stage == _Stage.recording)
                        Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Row(
                            children: [
                              Icon(Icons.circle, color: p.error, size: 12),
                              const SizedBox(width: 6),
                              Text('$mm:$ss', style: t.titleMedium?.copyWith(color: Colors.white)),
                            ],
                          ),
                        )
                      else if (_camera.canSwitch && _stage == _Stage.ready)
                        IconButton(
                          tooltip: 'Switch camera',
                          icon: const Icon(Icons.cameraswitch_outlined, color: Colors.white),
                          onPressed: () async {
                            await _camera.switchCamera();
                            if (mounted) setState(() {});
                          },
                        ),
                    ],
                  ),
                  if (_error != null)
                    Expanded(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: t.bodyLarge?.copyWith(color: Colors.white),
                          ),
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  if (_error == null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      child: Column(
                        children: [
                          if (_stage == _Stage.ready || _stage == _Stage.countdown)
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                tip,
                                textAlign: TextAlign.center,
                                style: t.bodyMedium?.copyWith(color: Colors.white),
                              ),
                            ),
                          const SizedBox(height: 16),
                          _RecordButton(
                            recording: _stage == _Stage.recording,
                            enabled: _stage == _Stage.ready || _stage == _Stage.recording,
                            onTap: _stage == _Stage.recording ? _stop : _countdown,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.recording, required this.enabled, required this.onTap});
  final bool recording;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: recording ? 'Stop recording' : 'Start recording',
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4),
          ),
          alignment: Alignment.center,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: recording ? 28 : 56,
            height: recording ? 28 : 56,
            decoration: BoxDecoration(
              color: enabled ? p.error : p.textMuted,
              borderRadius: BorderRadius.circular(recording ? 6 : 28),
            ),
          ),
        ),
      ),
    );
  }
}
