import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_palette.dart';
import '../../settings/app_settings.dart';
import '../analysis/set_analysis.dart';
import '../engine/analysis_profile.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../programs/form_programs.dart';
import 'breakdown/breakdown_playback.dart';
import 'breakdown/dashboard.dart';
import 'breakdown/height_graph.dart';
import 'breakdown/overlay_painter.dart';
import 'breakdown_models.dart';

/// A recorded set played back under its breakdown: score, phases, rep cards,
/// the height graph, the one fix, live values, the current rep's checks and
/// numbers, all following the video.
class BreakdownScreen extends ConsumerStatefulWidget {
  const BreakdownScreen({super.key, required this.view, this.actions = const []});
  final BreakdownView view;

  /// Extra buttons for the app bar.
  final List<Widget> actions;

  @override
  ConsumerState<BreakdownScreen> createState() => _BreakdownScreenState();
}

class _BreakdownScreenState extends ConsumerState<BreakdownScreen> {
  BreakdownPlayback? _playback;
  String? _videoError;
  double _speed = 1;
  late final FormProgram? _program = formProgramFor(widget.view.exercise);

  SetAnalysis get _a => widget.view.analysis;

  @override
  void initState() {
    super.initState();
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
    _playback?.dispose();
    // A video recorded here (or the picker's copy) goes once the breakdown
    // closes; the numbers are already saved.
    final path = widget.view.videoPath;
    if (path != null && isAppCacheVideo(path)) {
      try {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    super.dispose();
  }

  void _seek(Duration t) => _playback?.seek(t);

  @override
  Widget build(BuildContext context) {
    final language = ref.watch(settingsProvider).coachLanguage;
    final p = context.palette;
    final playback = _playback;
    return Scaffold(
      appBar: AppBar(title: const Text('Set breakdown'), actions: widget.actions),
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
  });
  final SetAnalysis analysis;
  final String exerciseName;
  final Duration? position;
  final FormProgram? program;
  final CoachLanguage language;
  final ValueChanged<Duration>? onSeek;
  final String? notice;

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
        const SizedBox(height: 10),
        HeadlineBanner(text: a.headline.of(language), clean: clean),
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
