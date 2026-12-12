import 'package:flutter/material.dart';

import '../../../../core/theme/app_palette.dart';
import '../../analysis/set_analysis.dart';
import '../../engine/analysis_profile.dart';
import '../../engine/phrases.dart';

/// Colours of the breakdown's data, on top of the app palette: the rising
/// part of a rep, the lowering part (also the fix banner), and the numbered
/// live values.
abstract final class BreakdownColors {
  static const rise = Color(0xFF22D3EE);
  static const lower = Color(0xFFF0468C);
  static const amber = Color(0xFFF5A524);
  static const violet = Color(0xFFA78BFA);

  static List<Color> markers(AppPalette p) => [p.accent, amber, rise, violet];
}

const _tabular = [FontFeature.tabularFigures()];

Color scoreColor(AppPalette p, int score) => score >= 85 ? p.accentText : (score >= 70 ? p.warning : p.error);

/// "0–10 s" for a block of a hold or cardio set.
String blockLabel(SetAnalysis a, RepResult r) {
  final first = a.reps.isEmpty ? Duration.zero : a.reps.first.start;
  final from = ((r.start - first).inMilliseconds / 1000).round();
  final to = ((r.end - first).inMilliseconds / 1000).round();
  return '$from–$to s';
}

/// Exercise, set score and the speed of the tracked point right now.
class BreakdownHeader extends StatelessWidget {
  const BreakdownHeader({
    super.key,
    required this.analysis,
    required this.exerciseName,
    required this.subtitle,
    required this.speed,
    required this.rising,
  });
  final SetAnalysis analysis;
  final String exerciseName;
  final String subtitle;
  final double? speed;
  final bool rising;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final empty = !analysis.scored;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                exerciseName.toUpperCase(),
                style: t.titleLarge?.copyWith(fontWeight: FontWeight.w900, height: 1.05),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 3),
              Text(subtitle, style: t.bodySmall?.copyWith(color: p.textSecondary)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              empty ? '–' : '${analysis.score}',
              style: t.headlineMedium?.copyWith(
                fontWeight: FontWeight.w900,
                color: empty ? p.textMuted : scoreColor(p, analysis.score),
                fontFeatures: _tabular,
                height: 1,
              ),
            ),
            Text('/100', style: t.labelSmall?.copyWith(color: p.textMuted)),
          ],
        ),
        if (speed != null) ...[
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    speed!.toStringAsFixed(2),
                    style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontFeatures: _tabular, height: 1),
                  ),
                  const SizedBox(width: 2),
                  Text('m/s', style: t.labelSmall?.copyWith(color: p.textSecondary)),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    rising ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                    color: rising ? BreakdownColors.rise : BreakdownColors.lower,
                    size: 18,
                  ),
                  Text(
                    rising ? 'rising' : 'lowering',
                    style: t.labelSmall?.copyWith(color: rising ? BreakdownColors.rise : BreakdownColors.lower),
                  ),
                ],
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One of the four parts of a rep, lit while the video is in it.
class PhaseTab extends StatelessWidget {
  const PhaseTab({super.key, required this.label, required this.active});
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    return Semantics(
      selected: active,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? BreakdownColors.rise : p.elevated,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.labelMedium?.copyWith(
            color: active ? Colors.black : p.textSecondary,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class PhaseTabs extends StatelessWidget {
  const PhaseTabs({super.key, required this.names, required this.current, required this.language});
  final Map<MovePhase, Phrase> names;
  final MovePhase? current;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final phase in MovePhase.values) ...[
        if (phase != MovePhase.values.first) const SizedBox(width: 6),
        Expanded(
          child: PhaseTab(label: names[phase]?.of(language) ?? '', active: phase == current),
        ),
      ],
    ],
  );
}

/// A rep's (or block's) score with a strip showing how each check went.
class RepCard extends StatelessWidget {
  const RepCard({super.key, required this.label, required this.result, required this.selected, required this.onTap});
  final String label;
  final RepResult result;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      label: result.scored ? '$label, score ${result.score}' : '$label, not scored',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(7, 5, 7, 6),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: selected ? BreakdownColors.rise : p.border, width: selected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: t.labelSmall?.copyWith(color: p.textMuted), maxLines: 1),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  result.scored ? '${result.score}' : '–',
                  style: t.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: result.scored ? scoreColor(p, result.score) : p.textMuted,
                    fontFeatures: _tabular,
                    height: 1.1,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  for (final c in result.checks) ...[
                    Expanded(
                      child: Container(
                        height: 3,
                        color: switch (c.status) {
                          CheckStatus.passed => p.accent,
                          CheckStatus.failed => p.error,
                          CheckStatus.notChecked => p.border,
                        },
                      ),
                    ),
                    const SizedBox(width: 1.5),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The one thing to fix, with its numbers.
class HeadlineBanner extends StatelessWidget {
  const HeadlineBanner({super.key, required this.text, required this.clean, this.onSpeak});
  final String text;
  final bool clean;
  final VoidCallback? onSpeak;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final bg = clean ? p.accentSoft : BreakdownColors.lower;
    final fg = clean ? p.accentText : Colors.white;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: t.bodyMedium?.copyWith(color: fg, fontWeight: FontWeight.w700),
            ),
          ),
          if (onSpeak != null)
            IconButton(
              tooltip: 'Read it out',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.volume_up_outlined, color: fg),
              onPressed: onSpeak,
            ),
        ],
      ),
    );
  }
}

/// Numbered values at the current moment, matching the numbers on the video.
class LivePanel extends StatelessWidget {
  const LivePanel({super.key, required this.readings, required this.language});
  final List<LiveReading> readings;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final colors = BreakdownColors.markers(p);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Now', style: t.titleSmall?.copyWith(color: BreakdownColors.rise)),
        const SizedBox(height: 6),
        for (var i = 0; i < readings.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 8,
                  backgroundColor: i < colors.length ? colors[i] : p.textMuted,
                  child: Text(
                    i < colors.length ? '${i + 1}' : '',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.black),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    readings[i].label.of(language),
                    style: t.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  readings[i].value == null ? '–' : formatValue(readings[i].value!, readings[i].unit, language),
                  style: t.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: i < colors.length ? colors[i] : p.text,
                    fontFeatures: _tabular,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One check in the current rep: passed, failed or not checked, with the
/// measured value.
class CheckRow extends StatelessWidget {
  const CheckRow({super.key, required this.info, required this.result, required this.language});
  final CheckInfo info;
  final CheckResult result;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final (icon, color) = switch (result.status) {
      CheckStatus.passed => (Icons.check_box, p.accentText),
      CheckStatus.failed => (Icons.cancel, p.error),
      CheckStatus.notChecked => (Icons.remove_circle_outline, p.textMuted),
    };
    final notChecked = result.status == CheckStatus.notChecked;
    final value = notChecked || result.value == null || info.unit == null
        ? ''
        : formatValue(result.value!, info.unit!, language);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(info.label.of(language), style: t.bodySmall?.copyWith(color: notChecked ? p.textMuted : p.text)),
                if (notChecked) ...[
                  Text('Not checked', style: t.labelSmall?.copyWith(color: p.textMuted)),
                  if (result.reason != null)
                    Text(result.reason!.of(language), style: t.labelSmall?.copyWith(color: p.textMuted)),
                ],
              ],
            ),
          ),
          if (value.isNotEmpty) ...[
            const SizedBox(width: 4),
            Text(
              value,
              style: t.bodySmall?.copyWith(color: color, fontWeight: FontWeight.w700, fontFeatures: _tabular),
            ),
          ],
        ],
      ),
    );
  }
}

class ChecksPanel extends StatelessWidget {
  const ChecksPanel({
    super.key,
    required this.title,
    required this.analysis,
    required this.rep,
    required this.language,
  });
  final String title;
  final SetAnalysis analysis;
  final RepResult rep;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: t.titleSmall),
        const SizedBox(height: 6),
        for (final c in rep.checks)
          if (analysis.checkInfo(c.id) case final info?) CheckRow(info: info, result: c, language: language),
      ],
    );
  }
}

/// Phase times and speeds of the current rep.
class RepNumbers extends StatelessWidget {
  const RepNumbers({super.key, required this.analysis, required this.rep, required this.language});
  final SetAnalysis analysis;
  final RepResult rep;
  final CoachLanguage language;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    String s(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';
    String ms(double? v) => v == null ? '–' : '${v.toStringAsFixed(2)} m/s';
    final items = <(String, String)>[
      for (final phase in MovePhase.values)
        if (rep.phaseTimes[phase] case final d?) (analysis.phaseNames[phase]?.of(language) ?? phase.name, s(d)),
      ('Peak speed', ms(rep.peakSpeed)),
      ('Average lift speed', ms(rep.avgSpeedUp)),
      if (rep.number > 1 && rep.speedVsFirst != null)
        ('Peak vs rep 1', '${rep.speedVsFirst! >= 0 ? '+' : ''}${(rep.speedVsFirst! * 100).round()}%'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Rep ${rep.number} numbers', style: t.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, value) in items)
              SizedBox(
                width: 98,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: t.labelSmall?.copyWith(color: p.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      value,
                      style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w700, fontFeatures: _tabular),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
