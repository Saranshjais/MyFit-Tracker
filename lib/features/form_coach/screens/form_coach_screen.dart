import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/feedback.dart';
import '../../exercises/exercise.dart';
import '../../exercises/exercise_repository.dart';
import '../../settings/app_settings.dart';
import '../device/coach_voice.dart';
import '../device/pose_camera.dart';
import '../device/screen_recorder.dart';
import '../engine/coach_director.dart';
import '../engine/form_analyzer.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../programs/form_programs.dart';
import 'coach_info_sheet.dart';
import 'skeleton_painter.dart';

/// Live form check: the camera picture with the body's joints drawn on it, a
/// coach that points out the joint to fix (on screen and out loud), and
/// optional screen recording to keep or share.
class FormCoachScreen extends ConsumerStatefulWidget {
  const FormCoachScreen({super.key, required this.exerciseId});
  final int exerciseId;

  /// Longest recording, to keep files a sensible size.
  static const maxRecording = Duration(minutes: 5);

  @override
  ConsumerState<FormCoachScreen> createState() => _FormCoachScreenState();
}

class _FormCoachScreenState extends ConsumerState<FormCoachScreen> with WidgetsBindingObserver {
  static bool _recordingExplained = false;

  Exercise? _exercise;
  FormProgram? _program;
  FormAnalyzer? _analyzer;
  CoachDirector? _director;
  PoseCamera? _camera;
  CoachVoice? _voice;
  late final ScreenRecorder _recorder;

  final _output = ValueNotifier<CoachOutput?>(null);
  final _recordingFor = ValueNotifier<Duration>(Duration.zero);
  String? _error;
  bool _cameraOn = false;
  Future<void> _cameraQueue = Future.value();
  bool _voiceMissing = false;
  bool _recording = false;
  bool _recordBusy = false;
  Timer? _recordTimer;
  String? _pendingVideo;
  bool _reviewing = false;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;

  CoachLanguage get _language => ref.read(settingsProvider).coachLanguage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recorder = ref.read(screenRecorderProvider);
    _recorder.onStoppedElsewhere = _recordingEndedElsewhere;
    _recorder.keepScreenOn(true);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordTimer?.cancel();
    if (_recording) _recorder.stop();
    _recorder.onStoppedElsewhere = null;
    _recorder.keepScreenOn(false);
    // Back to the normal status and navigation bars.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
    final camera = _camera;
    _cameraQueue.whenComplete(() => camera?.dispose());
    _voice?.stop();
    _output.dispose();
    _recordingFor.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final exercise = await ref.read(exerciseRepositoryProvider).byId(widget.exerciseId);
    if (!mounted) return;
    final program = exercise == null ? null : formProgramFor(exercise);
    if (exercise == null || program == null) {
      setState(() => _error = 'There is no form coach for this exercise yet.');
      return;
    }
    _exercise = exercise;
    _program = program;
    _camera = ref.read(poseCameraFactoryProvider)();
    _voice = ref.read(coachVoiceFactoryProvider)();
    // The voice can take a moment to load; the camera doesn't wait for it.
    unawaited(_setVoiceLanguage(_language));
    await _startCamera();
  }

  Future<void> _setVoiceLanguage(CoachLanguage language) async {
    final ok = await _voice?.setLanguage(language) ?? false;
    if (mounted) setState(() => _voiceMissing = !ok);
  }

  /// Runs camera operations one after another, so a quick pause and resume
  /// never opens the camera while it is still closing.
  Future<void> _enqueue(Future<void> Function() operation) {
    final next = _cameraQueue.then((_) => operation()).catchError((Object e) {
      debugPrint('Camera operation failed: $e');
    });
    _cameraQueue = next;
    return next;
  }

  /// Fresh coaching state: after a pause or camera switch, old timings would
  /// otherwise fire faults or turns straight away.
  void _resetCoach() {
    final program = _program!;
    _analyzer = FormAnalyzer(program);
    _director = CoachDirector(program);
    _output.value = null;
  }

  Future<void> _startCamera() => _enqueue(() async {
    final camera = _camera;
    if (!mounted || camera == null || _cameraOn) return;
    _resetCoach();
    setState(() => _error = null);
    try {
      await camera.start(_onPose);
      _cameraOn = true;
    } on PoseCameraException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() {});
  });

  Future<void> _stopCamera() => _enqueue(() async {
    if (!_cameraOn) return;
    _cameraOn = false;
    await _camera?.stop();
    if (mounted) setState(() {});
  });

  Future<void> _switchCamera() => _enqueue(() async {
    final camera = _camera;
    if (camera == null || !_cameraOn) return;
    try {
      await camera.switchCamera();
      _resetCoach();
    } on PoseCameraException catch (e) {
      _cameraOn = false;
      _error = e.message;
    }
    if (mounted) setState(() {});
  });

  void _onPose(PoseFrame? frame, Duration time) {
    final analyzer = _analyzer, director = _director;
    if (!mounted || !_cameraOn || analyzer == null || director == null) return;
    final out = director.update(analyzer.update(frame, time));
    _output.value = out;
    final say = out.say;
    final settings = ref.read(settingsProvider);
    if (say != null && settings.coachVoice && !_voiceMissing) _voice?.say(say.of(settings.coachLanguage));
  }

  void _toggleVoice() {
    final turnOff = ref.read(settingsProvider).coachVoice;
    if (turnOff) _voice?.stop();
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(coachVoice: !turnOff));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        // Never record other apps: recording stops as soon as this one leaves
        // the screen.
        if (_recording) _stopRecording();
        _voice?.stop();
        _stopCamera();
      case AppLifecycleState.resumed:
        if (_pendingVideo != null) {
          final path = _pendingVideo!;
          _pendingVideo = null;
          _review(path);
        } else if (!_reviewing) {
          _startCamera();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  // ---------------------------------------------------------------------------
  // Recording

  Future<void> _toggleRecording() async {
    if (_recordBusy) return;
    if (_recording) return _stopRecording();
    if (!_recordingExplained) {
      final go = await _explainRecording();
      if (!go || !mounted) return;
      _recordingExplained = true;
    }
    setState(() => _recordBusy = true);
    final error = await _recorder.start(withSound: true);
    if (!mounted) return;
    setState(() => _recordBusy = false);
    if (error != null) {
      showSnack(context, error);
      return;
    }
    setState(() {
      _recording = true;
      _recordingFor.value = Duration.zero;
    });
    const tick = Duration(milliseconds: 500);
    _recordTimer = Timer.periodic(tick, (timer) {
      // `tick` counts every period that has passed, even if a callback was late.
      final elapsed = tick * timer.tick;
      _recordingFor.value = elapsed;
      if (elapsed >= FormCoachScreen.maxRecording) _stopRecording();
    });
  }

  Future<void> _stopRecording() async {
    if (!_recording) return;
    _recordTimer?.cancel();
    setState(() {
      _recording = false;
      _recordBusy = true;
    });
    final path = await _recorder.stop();
    if (!mounted) return;
    setState(() => _recordBusy = false);
    _videoReady(path);
  }

  void _recordingEndedElsewhere(String? path) {
    if (!_recording || !mounted) return;
    _recordTimer?.cancel();
    setState(() => _recording = false);
    _videoReady(path);
  }

  /// Opens the review now if the app is on screen, otherwise when it comes
  /// back. Decided when the file is ready, as the app may have come back
  /// while the recording was being finished.
  void _videoReady(String? path) {
    final onScreen = _lifecycle == AppLifecycleState.resumed;
    if (path == null) {
      if (onScreen) showSnack(context, 'The recording was too short to save.');
    } else if (onScreen) {
      _review(path);
    } else {
      _pendingVideo = path;
    }
  }

  Future<void> _review(String path) async {
    if (_reviewing || !mounted) return;
    _reviewing = true;
    await _stopCamera();
    if (!mounted) return;
    await context.push('/form-check/video', extra: (path: path, title: _exercise?.name ?? 'Form check'));
    _reviewing = false;
    if (mounted && _lifecycle == AppLifecycleState.resumed) await _startCamera();
  }

  Future<bool> _explainRecording() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final t = Theme.of(context).textTheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Record your form check', style: t.titleLarge),
                const SizedBox(height: 10),
                Text(
                  'The video shows exactly what you see here: you, the joint lines, the fixes and the coach\'s '
                  'voice (through the microphone).\n\n'
                  'Android will ask to record the screen. If it offers "a single app", choose MyFit Tracker. '
                  'Pop-up notifications may appear in the video, so you may want Do Not Disturb on.\n\n'
                  'The video stays on this phone. Nothing is uploaded unless you share it.',
                  style: t.bodyMedium?.copyWith(height: 1.4),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.fiber_manual_record),
                  label: const Text('Start recording'),
                ),
              ],
            ),
          ),
        );
      },
    );
    return result ?? false;
  }

  // ---------------------------------------------------------------------------
  // UI

  Future<void> _close() async {
    if (_recording) {
      await _stopRecording();
      return;
    }
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider.select((s) => s.coachLanguage), (_, language) => _setVoiceLanguage(language));
    final settings = ref.watch(settingsProvider);
    final program = _program;
    final camera = _camera;

    return PopScope(
      canPop: !_recording,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (camera != null && _cameraOn) _CameraWithSkeleton(camera: camera, output: _output),
            if (_error != null)
              _ErrorPanel(message: _error!, onRetry: _program == null ? null : _startCamera, onClose: _close)
            else if (!_cameraOn)
              const Center(child: CircularProgressIndicator()),
            SafeArea(
              child: Column(
                children: [
                  _TopBar(
                    title: _exercise?.name ?? 'Form check',
                    program: program,
                    output: _output,
                    recording: _recording,
                    voiceOn: settings.coachVoice,
                    canSwitch: camera?.canSwitch ?? false,
                    onClose: _close,
                    onInfo: program == null ? null : () => showCoachInfo(context, program, settings.coachLanguage),
                    onVoice: _toggleVoice,
                    onSwitch: _switchCamera,
                  ),
                  const Spacer(),
                  if (program != null && _error == null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_voiceMissing && settings.coachVoice)
                            _Notice(
                              settings.coachLanguage == CoachLanguage.hindi
                                  ? 'No Hindi voice on this phone, so the coach shows text only. Install one in '
                                        'phone Settings › Text-to-speech, or switch the coach to English.'
                                  : 'No text-to-speech voice on this phone, so the coach shows text only.',
                            ),
                          ValueListenableBuilder(
                            valueListenable: _output,
                            builder: (context, out, _) =>
                                _MessageCard(output: out, program: program, language: settings.coachLanguage),
                          ),
                          const SizedBox(height: 14),
                          _RecordButton(
                            recording: _recording,
                            busy: _recordBusy,
                            elapsed: _recordingFor,
                            onTap: _cameraOn ? _toggleRecording : null,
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

/// The camera picture scaled to fit the screen, with the joints drawn on top
/// at exactly the same scale.
class _CameraWithSkeleton extends StatelessWidget {
  const _CameraWithSkeleton({required this.camera, required this.output});
  final PoseCamera camera;
  final ValueNotifier<CoachOutput?> output;

  @override
  Widget build(BuildContext context) {
    const p = AppPalette.dark;
    final size = camera.pictureSize ?? const Size(720, 1280);
    return Center(
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              camera.buildPreview(),
              ValueListenableBuilder(
                valueListenable: output,
                builder: (context, out, _) => CustomPaint(
                  painter: SkeletonPainter(
                    pose: out?.assessment.pose,
                    faultJoints: out?.faultJoints ?? const {},
                    mirrored: camera.mirrored,
                    good: p.accent,
                    fault: p.error,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.program,
    required this.output,
    required this.recording,
    required this.voiceOn,
    required this.canSwitch,
    required this.onClose,
    required this.onInfo,
    required this.onVoice,
    required this.onSwitch,
  });

  final String title;
  final FormProgram? program;
  final ValueNotifier<CoachOutput?> output;
  final bool recording;
  final bool voiceOn;
  final bool canSwitch;
  final VoidCallback onClose;
  final VoidCallback? onInfo;
  final VoidCallback onVoice;
  final VoidCallback onSwitch;

  @override
  Widget build(BuildContext context) {
    final program = this.program;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(
        children: [
          _RoundButton(icon: Icons.close, tooltip: recording ? 'Stop recording' : 'Close', onTap: onClose),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                ),
                if (program != null)
                  ValueListenableBuilder(
                    valueListenable: output,
                    builder: (context, out, _) {
                      final view = out?.assessment.view ?? program.view;
                      final parts = [
                        view == CameraView.side ? 'Side view' : 'Front view',
                        if (program.limited != null) 'Limited check',
                      ];
                      return Text(parts.join(' · '), style: const TextStyle(color: Colors.white70, fontSize: 12.5));
                    },
                  ),
              ],
            ),
          ),
          if (!recording && onInfo != null)
            _RoundButton(icon: Icons.info_outline, tooltip: 'What the coach checks', onTap: onInfo!),
          _RoundButton(
            icon: voiceOn ? Icons.volume_up : Icons.volume_off,
            tooltip: voiceOn ? 'Mute coach' : 'Unmute coach',
            onTap: onVoice,
          ),
          if (!recording && canSwitch)
            _RoundButton(icon: Icons.cameraswitch, tooltip: 'Switch camera', onTap: onSwitch),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4),
    child: Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, color: Colors.white),
        onPressed: onTap,
      ),
    ),
  );
}

/// The coach's current message: what to fix (red), praise (green) or how to
/// get set up.
class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.output, required this.program, required this.language});
  final CoachOutput? output;
  final FormProgram program;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) {
    const p = AppPalette.dark;
    final message = output?.message ?? CoachMessage(program.setup, CoachTone.setup);
    final (color, icon) = switch (message.tone) {
      CoachTone.fault => (p.error, Icons.error_outline),
      CoachTone.good => (p.accent, Icons.check_circle_outline),
      CoachTone.setup => (p.warning, Icons.photo_camera_front_outlined),
    };
    final settingUp = message.tone == CoachTone.setup;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(14),
          border: Border(left: BorderSide(color: color, width: 5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color, size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message.phrase.of(language),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
            if (settingUp && message.phrase != program.setup) ...[
              const SizedBox(height: 8),
              Text(
                program.setup.of(language),
                style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.3),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.72), borderRadius: BorderRadius.circular(10)),
    child: Text(text, style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.3)),
  );
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.recording, required this.busy, required this.elapsed, required this.onTap});
  final bool recording;
  final bool busy;
  final ValueNotifier<Duration> elapsed;
  final VoidCallback? onTap;

  static String _clock(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    const red = Color(0xFFFF3B3B);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Semantics(
          button: true,
          label: recording ? 'Stop recording' : 'Record video',
          child: GestureDetector(
            key: const Key('record-button'),
            onTap: busy ? null : onTap,
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 4),
                color: Colors.black38,
              ),
              alignment: Alignment.center,
              child: busy
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
                    )
                  : AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: recording ? 26 : 50,
                      height: recording ? 26 : 50,
                      decoration: BoxDecoration(
                        color: onTap == null ? Colors.white24 : red,
                        borderRadius: BorderRadius.circular(recording ? 6 : 25),
                      ),
                    ),
            ),
          ),
        ),
        if (recording) ...[
          const SizedBox(width: 14),
          ValueListenableBuilder(
            valueListenable: elapsed,
            builder: (context, d, _) => Row(
              children: [
                const Icon(Icons.circle, color: red, size: 12),
                const SizedBox(width: 6),
                Text(
                  _clock(d),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry, required this.onClose});
  final String message;
  final VoidCallback? onRetry;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 48),
          const SizedBox(height: 14),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton(onPressed: onClose, child: const Text('Close')),
              if (onRetry != null) ...[
                const SizedBox(width: 12),
                FilledButton(onPressed: onRetry, child: const Text('Try again')),
              ],
            ],
          ),
        ],
      ),
    ),
  );
}
