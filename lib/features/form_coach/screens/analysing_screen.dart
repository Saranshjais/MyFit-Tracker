import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/core_providers.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/feedback.dart';
import '../../exercises/exercise.dart';
import '../../exercises/exercise_repository.dart';
import '../analysis/form_analysis_repository.dart';
import '../analysis/set_analyzer.dart';
import '../device/video_frames.dart';
import '../device/video_pose_tracker.dart';
import '../programs/form_programs.dart';
import 'breakdown_models.dart';

/// Tracks the body through the video with a progress bar, works out the
/// breakdown, saves its numbers and shows it.
class AnalysingScreen extends ConsumerStatefulWidget {
  const AnalysingScreen({super.key, required this.request});
  final BreakdownRequest request;

  @override
  ConsumerState<AnalysingScreen> createState() => _AnalysingScreenState();
}

class _AnalysingScreenState extends ConsumerState<AnalysingScreen> {
  Exercise? _exercise;
  int _done = 0;
  int _total = 0;
  bool _analysing = false;
  bool _cancelled = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  /// True once the breakdown screen has taken over the video.
  bool _handedOver = false;

  @override
  void dispose() {
    _cancelled = true;
    // Leaving after an error (or mid-way) still cleans up the app's copy.
    if (!_handedOver) _discardVideo();
    super.dispose();
  }

  void _discardVideo() {
    if (widget.request.deleteVideoWhenDone) deleteVideoFile(widget.request.path);
  }

  Future<void> _run() async {
    setState(() {
      _error = null;
      _done = 0;
      _total = 0;
      _analysing = false;
      _cancelled = false;
    });
    final req = widget.request;
    try {
      final exercise = await ref.read(exerciseRepositoryProvider).byId(req.exerciseId);
      if (exercise == null) throw const VideoReadException('This exercise no longer exists.');
      if (mounted) setState(() => _exercise = exercise);
      final track = await ref
          .read(videoPoseTrackerProvider)
          .track(
            req.path,
            accuracy: req.accuracy,
            onProgress: (done, total) {
              if (!mounted) return;
              setState(() {
                _done = done;
                _total = total;
              });
            },
            isCancelled: () => _cancelled,
          );
      if (!mounted) return;
      setState(() => _analysing = true);
      // Let the "working out" message show before the analysis runs.
      await Future<void>.delayed(Duration.zero);
      final analysis = analyzeSet(
        exercise: exercise.name,
        program: formProgramFor(exercise),
        track: track,
        heightCm: req.heightCm,
      );
      int? savedId;
      String? saveError;
      if (analysis.reps.isNotEmpty) {
        // A breakdown that can't be saved is still worth seeing.
        try {
          savedId = await ref.read(formAnalysisRepositoryProvider).save(exercise.id, analysis);
          ref.read(workoutRevisionProvider.notifier).bump();
        } catch (e) {
          saveError = 'This breakdown could not be saved ($e). It is shown here only.';
        }
      }
      if (!mounted) return;
      if (saveError != null) showSnack(context, saveError);
      _handedOver = true;
      context.pushReplacement(
        '/breakdown/view',
        extra: BreakdownView(
          exercise: exercise,
          analysis: analysis,
          videoPath: req.path,
          savedId: savedId,
          sessionExerciseId: req.sessionExerciseId,
          deleteVideoWhenDone: req.deleteVideoWhenDone,
        ),
      );
    } on TrackingCancelled {
      _discardVideo();
      if (mounted) context.pop();
    } on VideoReadException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Something went wrong while analysing this video ($e).');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final progress = _total == 0 ? null : (_done / _total).clamp(0.0, 1.0);
    return Scaffold(
      appBar: AppBar(title: Text(_exercise?.name ?? 'Analyse a set')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: _error != null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.error_outline, color: p.error, size: 40),
                      const SizedBox(height: 12),
                      Text(_error!, textAlign: TextAlign.center, style: t.bodyLarge),
                      const SizedBox(height: 20),
                      FilledButton(onPressed: _run, child: const Text('Try again')),
                      const SizedBox(height: 8),
                      TextButton(onPressed: () => context.pop(), child: const Text('Back')),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.accessibility_new, color: p.accentText, size: 48),
                      const SizedBox(height: 16),
                      Text(
                        _analysing
                            ? 'Working out your reps…'
                            : _total == 0
                            ? 'Opening the video…'
                            : 'Tracking 33 points · frame $_done of $_total',
                        textAlign: TextAlign.center,
                        style: t.titleMedium,
                      ),
                      const SizedBox(height: 16),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(value: _analysing ? null : progress, minHeight: 10),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Runs entirely on your phone. Your video never leaves it.',
                        textAlign: TextAlign.center,
                        style: t.bodySmall?.copyWith(color: p.textMuted),
                      ),
                      const SizedBox(height: 24),
                      if (!_analysing)
                        Center(
                          child: TextButton(
                            onPressed: () => setState(() => _cancelled = true),
                            child: const Text('Cancel'),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
