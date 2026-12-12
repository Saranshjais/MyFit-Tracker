import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/inputs.dart';
import '../../exercises/exercise.dart';
import '../../profile/profile_widgets.dart';
import '../../profile/user_profile.dart';
import '../../settings/app_settings.dart';
import '../device/video_pose_tracker.dart';
import '../programs/form_programs.dart';
import 'breakdown_models.dart';

/// Picks a video from the phone. Replaced in tests.
abstract class VideoPicker {
  /// The chosen video's path, or null when nothing was picked.
  Future<String?> pick();
}

class DeviceVideoPicker implements VideoPicker {
  @override
  Future<String?> pick() async => (await FilePicker.pickFile(type: FileType.video))?.path;
}

final videoPickerProvider = Provider<VideoPicker>((ref) => DeviceVideoPicker());

/// Opens a set breakdown on the exercise page.
class AnalyseSetCard extends ConsumerWidget {
  const AnalyseSetCard({super.key, required this.exercise});
  final Exercise exercise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    return AppCard(
      onTap: () => showAnalyseSetup(context, ref, exercise: exercise),
      child: Row(
        children: [
          IconTile(icon: Icons.insights, color: p.accentText, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Analyse a set', style: t.titleMedium),
                const SizedBox(height: 2),
                Text('Film a set or pick a video: a score for every rep, your tempo and one fix.', style: t.bodySmall),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: p.textMuted),
        ],
      ),
    );
  }
}

class _SetupChoice {
  const _SetupChoice({required this.record, required this.heightCm, required this.accuracy, required this.saveHeight});
  final bool record;
  final double? heightCm;
  final TrackAccuracy accuracy;
  final bool saveHeight;
}

/// Asks how to get the video (record or pick), the person's height and how
/// carefully to track, then runs the breakdown.
Future<void> showAnalyseSetup(
  BuildContext context,
  WidgetRef ref, {
  required Exercise exercise,
  int? sessionExerciseId,
}) async {
  final choice = await showModalBottomSheet<_SetupChoice>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AnalyseSetupSheet(exercise: exercise),
  );
  if (choice == null || !context.mounted) return;
  if (choice.saveHeight && choice.heightCm != null) {
    final profile = ref.read(profileProvider);
    await ref
        .read(profileProvider.notifier)
        .save(UserProfile.fromMap({...profile.toMap(), 'height_cm': choice.heightCm}));
    if (!context.mounted) return;
  }
  final path = choice.record
      ? await context.push<String>('/breakdown/record', extra: exercise)
      : await ref.read(videoPickerProvider).pick();
  if (path == null || !context.mounted) return;
  await context.push(
    '/breakdown/new',
    extra: BreakdownRequest(
      exerciseId: exercise.id,
      path: path,
      accuracy: choice.accuracy,
      heightCm: choice.heightCm,
      sessionExerciseId: sessionExerciseId,
      deleteVideoWhenDone: choice.record || isPickerCopy(path),
    ),
  );
}

class _AnalyseSetupSheet extends ConsumerStatefulWidget {
  const _AnalyseSetupSheet({required this.exercise});
  final Exercise exercise;

  @override
  ConsumerState<_AnalyseSetupSheet> createState() => _AnalyseSetupSheetState();
}

class _AnalyseSetupSheetState extends ConsumerState<_AnalyseSetupSheet> {
  final _form = GlobalKey<FormState>();
  final _height = HeightInputController();
  var _accuracy = TrackAccuracy.best;
  var _saveHeight = true;
  late final bool _profileHasHeight;

  @override
  void initState() {
    super.initState();
    final h = ref.read(profileProvider).heightCm;
    _profileHasHeight = h != null;
    _height.set(h);
  }

  @override
  void dispose() {
    _height.dispose();
    super.dispose();
  }

  void _go({required bool record}) {
    if (!(_form.currentState?.validate() ?? true)) return;
    final unit = ref.read(settingsProvider).lengthUnit;
    final h = _height.valueCm(unit);
    Navigator.of(context).pop(
      _SetupChoice(
        record: record,
        heightCm: h,
        accuracy: _accuracy,
        saveHeight: !_profileHasHeight && _saveHeight && h != null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final settings = ref.watch(settingsProvider);
    final program = formProgramFor(widget.exercise);
    final tip =
        program?.setup.of(settings.coachLanguage) ??
        'Film side-on, about 2.5 m away, with your whole body in view and the phone still.';
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Analyse a set', style: t.titleLarge),
              const SizedBox(height: 4),
              Text(widget.exercise.name, style: t.bodyMedium?.copyWith(color: p.textSecondary)),
              const SizedBox(height: 14),
              AppCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.videocam_outlined, color: p.accentText, size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Text(tip, style: t.bodySmall)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              HeightInput(controller: _height, unit: settings.lengthUnit, onChanged: () => setState(() {})),
              const SizedBox(height: 4),
              Text(
                'Used to turn pixels into real centimetres and speeds.',
                style: t.bodySmall?.copyWith(color: p.textMuted),
              ),
              if (!_profileHasHeight)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _saveHeight,
                  onChanged: (v) => setState(() => _saveHeight = v ?? true),
                  title: const Text('Save to my profile'),
                ),
              const SizedBox(height: 12),
              Text('Accuracy', style: t.labelLarge),
              const SizedBox(height: 8),
              PillTabs(
                labels: const ['Best', 'Faster'],
                selected: _accuracy.index,
                onChanged: (i) => setState(() => _accuracy = TrackAccuracy.values[i]),
              ),
              const SizedBox(height: 6),
              Text(
                _accuracy == TrackAccuracy.best
                    ? 'Every frame, the most careful tracking. Takes longer.'
                    : 'Every second frame. About twice as quick.',
                style: t.bodySmall?.copyWith(color: p.textMuted),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => _go(record: false),
                icon: const Icon(Icons.video_library_outlined),
                label: const Text('Pick a video'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _go(record: true),
                icon: const Icon(Icons.fiber_manual_record),
                label: const Text('Record a set'),
              ),
              const SizedBox(height: 10),
              Text(
                'Everything runs on your phone. Your video never leaves it.',
                textAlign: TextAlign.center,
                style: t.bodySmall?.copyWith(color: p.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
