import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/utils/dates.dart';
import '../../../core/widgets/cards.dart';
import '../../settings/app_settings.dart';
import '../analysis/form_analysis_repository.dart';
import '../engine/analysis_profile.dart';
import 'breakdown/dashboard.dart';

/// Past breakdowns of an exercise: the latest score and fix, the trend of
/// recent scores and the list. Hidden until there is one.
class BreakdownHistoryCard extends ConsumerStatefulWidget {
  const BreakdownHistoryCard({super.key, required this.exerciseId});
  final int exerciseId;

  @override
  ConsumerState<BreakdownHistoryCard> createState() => _BreakdownHistoryCardState();
}

class _BreakdownHistoryCardState extends ConsumerState<BreakdownHistoryCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(breakdownsForExerciseProvider(widget.exerciseId)).value ?? const <SavedAnalysis>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final language = ref.watch(settingsProvider).coachLanguage;
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final latest = list.first;
    final older = list.skip(1).take(_all ? list.length : 4).toList();
    final trend = [
      for (final s in list.take(10).toList().reversed)
        if (s.analysis.scored) s.analysis.score,
    ];
    String score(SavedAnalysis s) => s.analysis.scored ? '${s.analysis.score}' : '–';
    Color scoreTint(SavedAnalysis s) => s.analysis.scored ? scoreColor(p, s.analysis.score) : p.textMuted;

    String what(SavedAnalysis s) => switch (s.analysis.kind) {
      AnalysisKind.reps => '${s.analysis.reps.length} ${s.analysis.reps.length == 1 ? 'rep' : 'reps'}',
      AnalysisKind.hold => '${((s.analysis.holdTime ?? Duration.zero).inMilliseconds / 1000).round()} s hold',
      AnalysisKind.cyclic => '${(s.analysis.duration.inMilliseconds / 1000).round()} s',
    };

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Set breakdowns', style: t.titleMedium)),
                if (trend.length >= 2)
                  SizedBox(
                    width: 96,
                    height: 28,
                    child: CustomPaint(painter: _Sparkline(trend, p.accentText, p.border)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            InkWell(
              key: const ValueKey('breakdown-latest'),
              onTap: () => context.push('/breakdown/${latest.id}'),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      score(latest),
                      style: t.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: scoreTint(latest),
                        height: 1,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Last: ${formatMediumDate(latest.createdAt)}, ${what(latest)}',
                            style: t.bodySmall?.copyWith(color: p.textSecondary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            latest.analysis.headline.of(language),
                            style: t.bodyMedium,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: p.textMuted),
                  ],
                ),
              ),
            ),
            if (older.isNotEmpty) ...[
              Divider(color: p.border, height: 20),
              for (final s in older)
                InkWell(
                  onTap: () => context.push('/breakdown/${s.id}'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(child: Text(formatMediumDate(s.createdAt), style: t.bodyMedium)),
                        Text(what(s), style: t.bodySmall?.copyWith(color: p.textMuted)),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 32,
                          child: Text(
                            score(s),
                            textAlign: TextAlign.end,
                            style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w800, color: scoreTint(s)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            if (!_all && list.length > 5)
              TextButton(onPressed: () => setState(() => _all = true), child: Text('Show all ${list.length}')),
          ],
        ),
      ),
    );
  }
}

/// Recent scores, oldest first, on a fixed 0–100 scale.
class _Sparkline extends CustomPainter {
  _Sparkline(this.scores, this.color, this.grid);
  final List<int> scores;
  final Color color;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (scores.length < 2) return;
    final lo = math.max(0, scores.reduce(math.min) - 10).toDouble();
    const hi = 100.0;
    Offset at(int i) => Offset(
      size.width * i / (scores.length - 1),
      size.height - size.height * ((scores[i] - lo) / math.max(1, hi - lo)).clamp(0.0, 1.0),
    );
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < scores.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(at(scores.length - 1), 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Sparkline old) => old.scores != scores || old.color != color;
}
