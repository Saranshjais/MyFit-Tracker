import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/cards.dart';
import '../../settings/app_settings.dart';
import '../engine/phrases.dart';

/// Language and voice of the live form coach.
class CoachSettingsScreen extends ConsumerWidget {
  const CoachSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    Future<void> update(AppSettings Function(AppSettings s) change) =>
        ref.read(settingsProvider.notifier).update(change);

    return Scaffold(
      appBar: AppBar(title: const Text('Form coach')),
      body: ListView(
        padding: pagePadding,
        children: [
          Text(
            'Open any exercise and tap "Check my form". The camera draws lines on your joints, shows the joint to '
            'fix in red and tells you how to fix it.',
            style: t.bodyMedium?.copyWith(color: p.textSecondary, height: 1.4),
          ),
          const SectionTitle('Coach language'),
          RadioGroup<CoachLanguage>(
            groupValue: settings.coachLanguage,
            onChanged: (v) => update((s) => s.copyWith(coachLanguage: v)),
            child: GroupCard(
              children: [
                for (final language in CoachLanguage.values)
                  RadioListTile<CoachLanguage>(
                    value: language,
                    title: Text(language.label),
                    subtitle: Text(CoachPhrases.goodFix.of(language)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          GroupCard(
            children: [
              SwitchListTile(
                value: settings.coachVoice,
                onChanged: (v) => update((s) => s.copyWith(coachVoice: v)),
                title: const Text('Speak corrections'),
                subtitle: const Text("Uses your phone's text-to-speech voice. Fixes are always shown on screen too."),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'The Hindi voice needs a Hindi text-to-speech voice on your phone (phone Settings › Text-to-speech). '
            'If there is none, the coach shows its fixes as text.\n\n'
            'The camera picture is checked on this phone and never saved or sent. Videos are only kept when you '
            'record and save them.',
            style: t.bodySmall?.copyWith(height: 1.4),
          ),
        ],
      ),
    );
  }
}
