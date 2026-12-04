import 'package:flutter/material.dart';

import '../../../core/theme/app_palette.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';

/// Explains where to put the phone, what the coach checks for this
/// exercise, and what it can't see.
Future<void> showCoachInfo(BuildContext context, FormProgram program, CoachLanguage language) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => CoachInfo(program: program, language: language),
    );

class CoachInfo extends StatelessWidget {
  const CoachInfo({super.key, required this.program, required this.language});
  final FormProgram program;
  final CoachLanguage language;

  static String viewName(CameraView v) => v == CameraView.side ? 'From the side' : 'From the front';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final views = [program.view, ...program.otherViews];

    Widget bullet(String text, {Color? color}) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Icon(Icons.circle, size: 7, color: color ?? p.accentText),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: t.bodyMedium?.copyWith(height: 1.35))),
        ],
      ),
    );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          children: [
            Text('What the coach checks', style: t.titleLarge),
            const SizedBox(height: 4),
            Text(program.exercise, style: t.bodySmall),
            const SizedBox(height: 16),
            Text('Set up', style: t.titleSmall),
            const SizedBox(height: 6),
            Text(program.setup.of(language), style: t.bodyMedium?.copyWith(height: 1.35)),
            for (final v in views) ...[
              const SizedBox(height: 16),
              Text(views.length > 1 ? viewName(v) : 'Fixes it watches for', style: t.titleSmall),
              const SizedBox(height: 6),
              for (final c in program.checksFor(v)) bullet(c.cue.of(language)),
            ],
            if (program.limited != null) ...[
              const SizedBox(height: 16),
              Text('What it can\'t see', style: t.titleSmall),
              const SizedBox(height: 6),
              bullet(program.limited!.of(language), color: p.warning),
            ],
            const SizedBox(height: 18),
            Text(
              'The coach reads your joints from the camera and can be wrong, especially in poor light, loose '
              'clothes or when something blocks the view. Use it as a guide, choose a weight you can control, '
              'and stop if anything hurts.\n\n'
              'Everything runs on this phone. The camera picture is not saved or sent anywhere; videos are only '
              'kept if you record and save them.',
              style: t.bodySmall?.copyWith(height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
