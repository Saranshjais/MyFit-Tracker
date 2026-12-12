import 'package:flutter/material.dart';

import 'breakdown_models.dart';

/// Shows a finished set breakdown.
class BreakdownScreen extends StatelessWidget {
  const BreakdownScreen({super.key, required this.view});
  final BreakdownView view;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: Column(
      children: [
        Text(view.exercise.name.toUpperCase()),
        Text('${view.analysis.score}'),
        Text(view.analysis.headline.en),
      ],
    ),
  );
}
