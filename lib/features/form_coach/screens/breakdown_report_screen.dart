import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/core_providers.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/utils/dates.dart';
import '../../../core/widgets/dialogs.dart';
import '../../settings/app_settings.dart';
import '../analysis/form_analysis_repository.dart';
import '../analysis/set_analysis.dart';
import '../engine/analysis_profile.dart';
import '../engine/phrases.dart';
import 'breakdown/dashboard.dart';
import 'breakdown_models.dart';

/// Every number of a breakdown on one page: each rep's score, phase times
/// and speeds, and each check's result in every rep. Opens from the
/// breakdown screen, or from history (where it can be deleted).
class BreakdownReportScreen extends ConsumerWidget {
  const BreakdownReportScreen({super.key, this.view, this.savedId}) : assert(view != null || savedId != null);
  final BreakdownView? view;
  final int? savedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (view != null) {
      return _Report(analysis: view!.analysis, title: view!.exercise.name, savedId: view!.savedId, canDelete: false);
    }
    return FutureBuilder<SavedAnalysis?>(
      future: ref.read(formAnalysisRepositoryProvider).get(savedId!),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final saved = snap.data;
        if (saved == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('This breakdown was deleted.')),
          );
        }
        return _Report(
          analysis: saved.analysis,
          title: saved.analysis.exercise,
          savedId: saved.id,
          date: saved.createdAt,
          canDelete: true,
        );
      },
    );
  }
}

class _Report extends ConsumerWidget {
  const _Report({required this.analysis, required this.title, required this.canDelete, this.savedId, this.date});
  final SetAnalysis analysis;
  final String title;
  final int? savedId;
  final DateTime? date;
  final bool canDelete;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete this breakdown?',
      message: 'Its scores and numbers will be gone.',
      confirm: 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await ref.read(formAnalysisRepositoryProvider).delete(savedId!);
    ref.read(workoutRevisionProvider.notifier).bump();
    if (context.mounted) context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = analysis;
    final language = ref.watch(settingsProvider).coachLanguage;
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final isReps = a.kind == AnalysisKind.reps;
    final clean = !a.reps.any((r) => r.checks.any((c) => c.status == CheckStatus.failed));
    final summary = [
      if (date != null) formatMediumDate(date!),
      switch (a.kind) {
        AnalysisKind.reps => '${a.reps.length} ${a.reps.length == 1 ? 'rep' : 'reps'}',
        AnalysisKind.hold => 'held ${((a.holdTime ?? Duration.zero).inMilliseconds / 1000).round()} s',
        AnalysisKind.cyclic => a.cadence == null ? 'cardio' : 'cadence ${a.cadence!.round()}/min',
      },
    ].join(', ');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Breakdown details'),
        actions: [
          if (canDelete && savedId != null)
            IconButton(
              tooltip: 'Delete breakdown',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(context, ref),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title.toUpperCase(), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                    const SizedBox(height: 2),
                    Text(summary, style: t.bodySmall?.copyWith(color: p.textSecondary)),
                  ],
                ),
              ),
              Text(
                a.scored ? '${a.score}' : '–',
                style: t.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                  color: a.scored ? scoreColor(p, a.score) : p.textMuted,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text('/100', style: t.labelSmall?.copyWith(color: p.textMuted)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          HeadlineBanner(text: a.headline.of(language), clean: clean),
          for (final n in a.notes) ...[
            const SizedBox(height: 6),
            Text(n.of(language), style: t.bodySmall?.copyWith(color: p.textMuted)),
          ],
          if (a.reps.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(isReps ? 'Reps' : 'Over time', style: t.titleMedium),
            const SizedBox(height: 8),
            for (final r in a.reps) _RepLine(analysis: a, rep: r, language: language),
            const SizedBox(height: 20),
            Text('Checks', style: t.titleMedium),
            const SizedBox(height: 4),
            Text(
              isReps ? 'Each rep: what was measured.' : 'Each 10-second block: what was measured.',
              style: t.bodySmall?.copyWith(color: p.textMuted),
            ),
            const SizedBox(height: 10),
            for (final info in a.checks) _CheckLine(analysis: a, info: info, language: language),
          ],
        ],
      ),
    );
  }
}

class _RepLine extends StatelessWidget {
  const _RepLine({required this.analysis, required this.rep, required this.language});
  final SetAnalysis analysis;
  final RepResult rep;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final a = analysis;
    final isReps = a.kind == AnalysisKind.reps;
    String s(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';
    final parts = [
      for (final phase in MovePhase.values)
        if (rep.phaseTimes[phase] case final d?) '${a.phaseNames[phase]?.of(language) ?? phase.name} ${s(d)}',
      if (rep.peakSpeed != null) 'peak ${rep.peakSpeed!.toStringAsFixed(2)} m/s',
      if (rep.number > 1 && rep.speedVsFirst != null)
        '${rep.speedVsFirst! >= 0 ? '+' : ''}${(rep.speedVsFirst! * 100).round()}% vs rep 1',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              isReps ? 'Rep ${rep.number}' : blockLabel(a, rep),
              style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          SizedBox(
            width: 36,
            child: Text(
              !isReps || rep.scored ? '${rep.score}' : '–',
              style: t.bodyMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: !isReps || rep.scored ? scoreColor(p, rep.score) : p.textMuted,
              ),
            ),
          ),
          Expanded(
            child: Text(parts.isEmpty ? '' : parts.join(', '), style: t.bodySmall?.copyWith(color: p.textSecondary)),
          ),
        ],
      ),
    );
  }
}

class _CheckLine extends StatelessWidget {
  const _CheckLine({required this.analysis, required this.info, required this.language});
  final SetAnalysis analysis;
  final CheckInfo info;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final aim = info.targetText(language);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(info.label.of(language), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
              if (aim != null) Text('aim $aim', style: t.bodySmall?.copyWith(color: p.textMuted)),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final r in analysis.reps)
                if (r.check(info.id) case final c?) _ResultChip(rep: r, result: c, info: info, language: language),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResultChip extends StatelessWidget {
  const _ResultChip({required this.rep, required this.result, required this.info, required this.language});
  final RepResult rep;
  final CheckResult result;
  final CheckInfo info;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final (color, mark) = switch (result.status) {
      CheckStatus.passed => (p.accentText, '✓'),
      CheckStatus.failed => (p.error, '✗'),
      CheckStatus.notChecked => (p.textMuted, '–'),
    };
    final value = result.status == CheckStatus.notChecked || result.value == null || info.unit == null
        ? (result.status == CheckStatus.notChecked ? 'not seen' : '')
        : formatValue(result.value!, info.unit!, language);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        '${rep.number} $mark $value'.trim(),
        style: t.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
