import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/feedback.dart';
import '../../settings/app_settings.dart';
import '../../workout/session_controller.dart';
import '../analysis/set_analysis.dart';
import '../engine/analysis_profile.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../device/coach_voice.dart';
import '../device/screen_recorder.dart';
import '../programs/form_programs.dart';
import 'breakdown/breakdown_playback.dart';
import 'breakdown/dashboard.dart';
import 'breakdown/height_graph.dart';
import 'breakdown/overlay_painter.dart';
import 'breakdown_models.dart';

/// Whether the screen can be recorded into a video (Android). Replaced in
/// tests.
final screenRecordingSupportedProvider = Provider<bool>((ref) => !kIsWeb && Platform.isAndroid);

/// A recorded set played back under its breakdown: score, phases, rep cards,
/// the height graph, the one fix, live values, the current rep's checks and
/// numbers, all following the video.
class BreakdownScreen extends ConsumerStatefulWidget {
  const BreakdownScreen({super.key, required this.view});
  final BreakdownView view;

  @override
  ConsumerState<BreakdownScreen> createState() => _BreakdownScreenState();
}

class _BreakdownScreenState extends ConsumerState<BreakdownScreen> {
  BreakdownPlayback? _playback;
  String? _videoError;
  double _speed = 1;
  late final FormProgram? _program = formProgramFor(widget.view.exercise);
  CoachVoice? _voice;
  // Kept here: dispose can't use ref, and must still stop a recording.
  late final ScreenRecorder _recorder = ref.read(screenRecorderProvider);
  bool _recordingVideo = false;
  bool _logged = false;
  VoidCallback? _endListener;

  SetAnalysis get _a => widget.view.analysis;

  @override
  void initState() {
    super.initState();
    _recorder; // Read while ref is usable.
    final path = widget.view.videoPath;
    if (path != null && _a.series != null) _open(path);
  }

  Future<void> _open(String path) async {
    final playback = ref.read(breakdownPlaybackFactoryProvider)(path);
    try {
      await playback.initialize();
      if (!mounted) {
        await playback.dispose();
        return;
      }
      setState(() => _playback = playback);
      await playback.play();
    } catch (e) {
      await playback.dispose();
      if (mounted) setState(() => _videoError = 'The video could not be played here. The numbers below still apply.');
    }
  }

  @override
  void dispose() {
    if (_recordingVideo) {
      _recorder.onStoppedElsewhere = null;
      _recorder.stop();
    }
    _voice?.stop();
    final listener = _endListener;
    if (listener != null) _playback?.position.removeListener(listener);
    _playback?.dispose();
    // A video recorded here (or the picker's copy) goes once the breakdown
    // closes; the numbers are already saved.
    final path = widget.view.videoPath;
    if (path != null && widget.view.deleteVideoWhenDone) deleteVideoFile(path);
    super.dispose();
  }

  void _seek(Duration t) => _playback?.seek(t);

  Future<void> _speak() async {
    final language = ref.read(settingsProvider).coachLanguage;
    final voice = _voice ??= ref.read(coachVoiceFactoryProvider)();
    await voice.setLanguage(language);
    final text = !_a.scored
        ? _a.headline.of(language)
        : language == CoachLanguage.hindi
        ? '100 में से ${_a.score}। ${_a.headline.hi}'
        : '${_a.score} out of 100. ${_a.headline.en}';
    await voice.say(text);
  }

  /// "Log 8 reps", "Log 0:32", or null when there is nothing to log.
  String? get _logLabel {
    if (widget.view.sessionExerciseId == null || _a.reps.isEmpty) return null;
    return switch (_a.kind) {
      AnalysisKind.reps => 'Log ${_a.reps.length} ${_a.reps.length == 1 ? 'rep' : 'reps'}',
      AnalysisKind.hold => () {
        final s = ((_a.holdTime ?? Duration.zero).inMilliseconds / 1000).round();
        return 'Log ${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
      }(),
      AnalysisKind.cyclic => null,
    };
  }

  Future<void> _log() async {
    final id = widget.view.sessionExerciseId;
    if (id == null) return;
    final controller = ref.read(sessionControllerProvider.notifier);
    final message = _a.kind == AnalysisKind.hold
        ? await controller.logFromBreakdown(id, seconds: ((_a.holdTime ?? Duration.zero).inMilliseconds / 1000).round())
        : await controller.logFromBreakdown(id, reps: _a.reps.length);
    if (!mounted) return;
    if (message != null) {
      showSnack(context, message);
      return;
    }
    setState(() => _logged = true);
    showSnack(context, 'Logged in your workout. Add the weight there if it is missing.');
  }

  /// Records the screen while the breakdown plays through once, then opens
  /// the video to save or share.
  Future<void> _saveVideo() async {
    final playback = _playback;
    if (playback == null || _recordingVideo) return;
    final recorder = _recorder;
    await playback.pause();
    await playback.seek(Duration.zero);
    await playback.setSpeed(1);
    final error = await recorder.start(withSound: false);
    if (!mounted) {
      // Left the screen while Android was asking: don't keep recording.
      if (error == null) await recorder.stop();
      return;
    }
    if (error != null) {
      showSnack(context, error);
      return;
    }
    setState(() {
      _recordingVideo = true;
      _speed = 1;
    });
    recorder.onStoppedElsewhere = (path) => _finishVideo(path, stopped: true);
    var last = Duration.zero;
    void listener() {
      final pos = playback.position.value;
      final looped = pos < last - const Duration(milliseconds: 500);
      final atEnd = playback.duration > Duration.zero && pos >= playback.duration - const Duration(milliseconds: 100);
      last = pos;
      if (looped || atEnd) _finishVideo(null);
    }

    _endListener = listener;
    playback.position.addListener(listener);
    await playback.play();
  }

  Future<void> _finishVideo(String? path, {bool stopped = false}) async {
    if (!_recordingVideo) return;
    final listener = _endListener;
    if (listener != null) _playback?.position.removeListener(listener);
    _endListener = null;
    final recorder = _recorder;
    recorder.onStoppedElsewhere = null;
    final file = stopped ? path : await recorder.stop();
    if (!mounted) return;
    setState(() => _recordingVideo = false);
    if (file == null) {
      showSnack(context, 'The video was not saved.');
      return;
    }
    await context.push('/form-check/video', extra: (path: file, title: '${widget.view.exercise.name} breakdown'));
  }

  @override
  Widget build(BuildContext context) {
    final language = ref.watch(settingsProvider).coachLanguage;
    final p = context.palette;
    final playback = _playback;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Set breakdown'),
        actions: _recordingVideo
            ? const []
            : [
                if (playback != null && ref.watch(screenRecordingSupportedProvider))
                  IconButton(tooltip: 'Save video', icon: const Icon(Icons.movie_outlined), onPressed: _saveVideo),
                IconButton(
                  tooltip: 'Details',
                  icon: const Icon(Icons.table_rows_outlined),
                  onPressed: () => context.push('/breakdown/report', extra: widget.view),
                ),
              ],
      ),
      body: SafeArea(
        child: playback == null
            ? (_videoError != null || widget.view.videoPath == null || _a.series == null
                  ? _Dashboard(
                      analysis: _a,
                      exerciseName: widget.view.exercise.name,
                      position: null,
                      program: _program,
                      language: language,
                      onSeek: null,
                      notice: _videoError,
                      onSpeak: _speak,
                      logLabel: _logLabel,
                      logged: _logged,
                      onLog: _log,
                    )
                  : const Center(child: CircularProgressIndicator()))
            : ValueListenableBuilder<Duration>(
                valueListenable: playback.position,
                builder: (context, position, _) => Column(
                  children: [
                    Expanded(
                      flex: 11,
                      child: _Dashboard(
                        analysis: _a,
                        exerciseName: widget.view.exercise.name,
                        position: position,
                        program: _program,
                        language: language,
                        onSeek: _seek,
                        onSpeak: _recordingVideo ? null : _speak,
                        logLabel: _recordingVideo ? null : _logLabel,
                        logged: _logged,
                        onLog: _log,
                      ),
                    ),
                    Expanded(
                      flex: 9,
                      child: ColoredBox(
                        color: Colors.black,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _VideoWithOverlay(
                              analysis: _a,
                              playback: playback,
                              position: position,
                              program: _program,
                              language: language,
                            ),
                            if (!_recordingVideo)
                              Positioned(
                                left: 8,
                                right: 8,
                                bottom: 6,
                                child: _Controls(
                                  playback: playback,
                                  speed: _speed,
                                  onSpeed: (s) {
                                    setState(() => _speed = s);
                                    playback.setSpeed(s);
                                  },
                                  accent: p.accent,
                                ),
                              ),
                          ],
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

/// Which rep (or block) and phase the video is in.
({int frame, int? rep, MovePhase? phase}) momentAt(SetAnalysis a, Duration? position) {
  final s = a.series;
  if (s == null || position == null || s.times.isEmpty) return (frame: 0, rep: a.reps.isEmpty ? null : 0, phase: null);
  final frame = s.frameAt(position);
  var rep = s.repAt[frame];
  if (rep == null && a.reps.isNotEmpty) {
    rep = 0;
    for (var k = 0; k < a.reps.length; k++) {
      if (a.reps[k].start <= position) rep = k;
    }
  }
  return (frame: frame, rep: rep, phase: s.phaseAt[frame]);
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({
    required this.analysis,
    required this.exerciseName,
    required this.position,
    required this.program,
    required this.language,
    required this.onSeek,
    this.notice,
    this.onSpeak,
    this.logLabel,
    this.logged = false,
    this.onLog,
  });
  final SetAnalysis analysis;
  final String exerciseName;
  final Duration? position;
  final FormProgram? program;
  final CoachLanguage language;
  final ValueChanged<Duration>? onSeek;
  final String? notice;
  final VoidCallback? onSpeak;
  final String? logLabel;
  final bool logged;
  final VoidCallback? onLog;

  @override
  Widget build(BuildContext context) {
    final a = analysis;
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final m = momentAt(a, position);
    final s = a.series;
    final rep = m.rep == null ? null : a.reps[m.rep!];
    final isReps = a.kind == AnalysisKind.reps;
    final view = a.view == CameraView.front ? 'Front view' : (a.view == CameraView.side ? 'Side view' : 'Video');
    final subtitle = switch (a.kind) {
      AnalysisKind.hold =>
        'Held ${((a.holdTime ?? Duration.zero).inMilliseconds / 1000).round()} s, '
            '${((a.goodFormShare ?? 0) * 100).round()}% in good form',
      AnalysisKind.cyclic => a.cadence == null ? view : 'Cadence ${a.cadence!.round()}/min',
      AnalysisKind.reps => a.reps.isEmpty ? view : '$view, rep ${(m.rep ?? 0) + 1} of ${a.reps.length}',
    };
    final speed = s == null || position == null ? null : s.speed[m.frame];
    final clean = !a.reps.any((r) => r.checks.any((c) => c.status == CheckStatus.failed));

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
      children: [
        BreakdownHeader(
          analysis: a,
          exerciseName: exerciseName,
          subtitle: subtitle,
          speed: speed,
          rising: s != null && position != null && s.rising[m.frame],
        ),
        if (isReps && a.phaseNames.isNotEmpty && a.reps.isNotEmpty) ...[
          const SizedBox(height: 10),
          PhaseTabs(names: a.phaseNames, current: m.phase, language: language),
        ],
        if (a.reps.isNotEmpty) ...[const SizedBox(height: 8), _RepStrip(analysis: a, current: m.rep, onSeek: onSeek)],
        const SizedBox(height: 10),
        HeadlineBanner(text: a.headline.of(language), clean: clean, onSpeak: onSpeak),
        if (logLabel != null) ...[
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: logged ? null : onLog,
            icon: Icon(logged ? Icons.check : Icons.playlist_add),
            label: Text(logged ? 'Logged' : logLabel!),
          ),
        ],
        if (s != null && position != null && onSeek != null) ...[
          const SizedBox(height: 10),
          Text('${a.pointLabel.of(language)} height above the lowest point', style: t.labelMedium),
          const SizedBox(height: 4),
          HeightGraph(
            analysis: a,
            position: position!,
            onSeek: onSeek!,
            rise: BreakdownColors.rise,
            lower: BreakdownColors.lower,
            grid: p.border,
            text: p.text,
          ),
        ],
        if (notice != null) ...[
          const SizedBox(height: 8),
          Text(notice!, style: t.bodySmall?.copyWith(color: p.warning)),
        ],
        for (final n in a.notes) ...[
          const SizedBox(height: 6),
          Text(n.of(language), style: t.bodySmall?.copyWith(color: p.textMuted)),
        ],
        if (rep != null) ...[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (s != null && position != null) ...[
                Expanded(
                  child: LivePanel(readings: s.liveAt(m.frame), language: language),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: ChecksPanel(
                  title: isReps ? 'Rep ${rep.number} checks' : 'Checks, ${blockLabel(a, rep)}',
                  analysis: a,
                  rep: rep,
                  language: language,
                ),
              ),
            ],
          ),
          if (isReps) ...[const SizedBox(height: 12), RepNumbers(analysis: a, rep: rep, language: language)],
        ],
      ],
    );
  }
}

class _RepStrip extends StatelessWidget {
  const _RepStrip({required this.analysis, required this.current, required this.onSeek});
  final SetAnalysis analysis;
  final int? current;
  final ValueChanged<Duration>? onSeek;

  @override
  Widget build(BuildContext context) {
    final a = analysis;
    final isReps = a.kind == AnalysisKind.reps;
    Widget card(int k) => RepCard(
      label: isReps ? 'rep ${a.reps[k].number}' : blockLabel(a, a.reps[k]),
      result: a.reps[k],
      selected: k == current,
      onTap: () => onSeek?.call(a.reps[k].start),
    );
    if (a.reps.length <= 5) {
      return Row(
        children: [
          for (var k = 0; k < a.reps.length; k++) ...[if (k > 0) const SizedBox(width: 6), Expanded(child: card(k))],
          for (var k = a.reps.length; k < 4; k++) ...[const SizedBox(width: 6), const Expanded(child: SizedBox())],
        ],
      );
    }
    return SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: a.reps.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, k) => SizedBox(width: 68, child: card(k)),
      ),
    );
  }
}

class _VideoWithOverlay extends StatelessWidget {
  const _VideoWithOverlay({
    required this.analysis,
    required this.playback,
    required this.position,
    required this.program,
    required this.language,
  });
  final SetAnalysis analysis;
  final BreakdownPlayback playback;
  final Duration position;
  final FormProgram? program;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = analysis.series!;
    final m = momentAt(analysis, position);
    final live = s.liveAt(m.frame);
    final pose = s.poses[m.frame];
    // Joints of this rep's failed checks that are at fault in this frame.
    final faults = <Joint>{};
    final rep = m.rep == null ? null : analysis.reps[m.rep!];
    if (rep != null && pose != null && program != null) {
      for (final c in rep.checks.where((c) => c.status == CheckStatus.failed)) {
        for (final check in program!.checks) {
          if (check.id != c.id) continue;
          faults.addAll(check.test(pose, Motion.none) ?? const {});
        }
      }
    }
    final size = s.imageSize;
    return Center(
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              playback.buildVideo(),
              CustomPaint(
                painter: BreakdownOverlayPainter(
                  series: s,
                  frame: m.frame,
                  faultJoints: faults,
                  markers: [for (final r in live) r.joints.isEmpty ? null : r.joints.first],
                  markerColors: BreakdownColors.markers(p),
                  good: p.accent,
                  fault: p.error,
                  trail: BreakdownColors.rise,
                  lineLabel: s.referenceY != null ? 'hip line' : (s.referenceX != null ? 'centre line' : null),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.playback, required this.speed, required this.onSpeed, required this.accent});
  final BreakdownPlayback playback;
  final double speed;
  final ValueChanged<double> onSpeed;
  final Color accent;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ValueListenableBuilder<bool>(
        valueListenable: playback.playing,
        builder: (context, playing, _) => IconButton.filled(
          tooltip: playing ? 'Pause' : 'Play',
          style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
          icon: Icon(playing ? Icons.pause : Icons.play_arrow),
          onPressed: playing ? playback.pause : playback.play,
        ),
      ),
      const Spacer(),
      for (final s in const [0.25, 0.5, 1.0])
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: ChoiceChip(
            label: Text(s == 1 ? '1×' : '$s×'),
            selected: speed == s,
            onSelected: (_) => onSpeed(s),
            visualDensity: VisualDensity.compact,
            selectedColor: accent,
            backgroundColor: Colors.black54,
            labelStyle: TextStyle(color: speed == s ? Colors.black : Colors.white, fontSize: 12),
            side: BorderSide.none,
            showCheckmark: false,
          ),
        ),
    ],
  );
}
