import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myfit_tracker/core/database/app_database.dart';
import 'package:myfit_tracker/features/exercises/exercise_repository.dart';
import 'package:myfit_tracker/features/form_coach/analysis/pose_track.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analysis.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analyzer.dart';
import 'package:myfit_tracker/features/form_coach/engine/analysis_profile.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';
import 'package:myfit_tracker/features/form_coach/screens/breakdown/breakdown_playback.dart';
import 'package:myfit_tracker/features/form_coach/screens/breakdown/dashboard.dart';
import 'package:myfit_tracker/features/form_coach/screens/breakdown_models.dart';
import 'package:myfit_tracker/features/profile/user_profile.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_playback.dart';
import '../helpers/pose_bodies.dart';
import '../helpers/set_tracks.dart';

SetAnalysis _analysis(String exercise, PoseTrack Function() track) => analyzeSet(
  exercise: exercise,
  program: allFormPrograms.firstWhere((p) => p.exercise == exercise),
  track: track(),
  heightCm: 175,
);

late FakePlayback playback;

Future<AppDatabase> _show(WidgetTester tester, SetAnalysis analysis, String exercise) async {
  playback = FakePlayback(analysis.duration);
  final db = await pumpApp(
    tester,
    profile: const UserProfile(name: 'S', heightCm: 175),
    overrides: [breakdownPlaybackFactoryProvider.overrideWithValue((_) => playback)],
  );
  final e = await tester.runAsync(
    () async => (await ExerciseRepository(db).all()).firstWhere((x) => x.name == exercise),
  );
  GoRouter.of(tester.element(find.byType(Scaffold).first)).push(
    '/breakdown/view',
    extra: BreakdownView(exercise: e!, analysis: analysis, videoPath: '/tmp/set.mp4'),
  );
  await tester.pumpAndSettle();
  return db;
}

Map<Joint, Landmark> _row(double f) => sideBody(thigh: 15, torso: 60, upperArm: -70 * f, forearm: 0);

void main() {
  final leaning = _analysis(
    'Barbell Curl',
    () => curlTrack(
      reps: const [CurlRep(), CurlRep(torsoAtTop: -25), CurlRep(torsoAtTop: -25), CurlRep(torsoAtTop: -25)],
    ),
  );

  testWidgets('shows name, score, reps and the fix', (tester) async {
    await _show(tester, leaning, 'Barbell Curl');
    expect(find.text('BARBELL CURL'), findsOneWidget);
    expect(find.text('${leaning.score}'), findsWidgets);
    expect(find.byType(RepCard), findsNWidgets(4));
    expect(find.text(leaning.headline.en), findsOneWidget);
    expect(playback.playing.value, isTrue, reason: 'plays straight away');
  });

  testWidgets('tapping a rep card seeks to that rep', (tester) async {
    await _show(tester, leaning, 'Barbell Curl');
    await tester.tap(find.byType(RepCard).at(2));
    await tester.pumpAndSettle();
    expect(playback.seeks.last, leaning.reps[2].start);
  });

  testWidgets('the dashboard follows the video', (tester) async {
    await _show(tester, leaning, 'Barbell Curl');
    final rep = leaning.reps[1];
    final s = leaning.series!;
    final lowering = [
      for (var i = 0; i < s.times.length; i++)
        if (s.repAt[i] == 1 && s.phaseAt[i] == MovePhase.back) s.times[i],
    ];
    playback.position.value = lowering[lowering.length ~/ 2];
    await tester.pumpAndSettle();
    expect(tester.widget<PhaseTab>(find.widgetWithText(PhaseTab, 'Lower')).active, isTrue);
    expect(tester.widget<PhaseTab>(find.widgetWithText(PhaseTab, 'Curl')).active, isFalse);
    await tester.scrollUntilVisible(
      find.widgetWithText(CheckRow, 'Not leaning back'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Rep 2 checks'), findsOneWidget);
    final row = tester.widget<CheckRow>(find.widgetWithText(CheckRow, 'Not leaning back'));
    expect(row.result.status, CheckStatus.failed);
    expect(
      find.descendant(of: find.widgetWithText(CheckRow, 'Not leaning back'), matching: find.textContaining('°')),
      findsOneWidget,
    );
    expect(rep.number, 2);
  });

  testWidgets('not-checked checks are shown as such', (tester) async {
    final row = _analysis(
      'Barbell Row',
      () => trackOf([
        for (final b in repBodies(_row, reps: 3)) hide(b, {Joint.leftEar, Joint.rightEar}),
      ]),
    );
    await _show(tester, row, 'Barbell Row');
    playback.position.value = row.reps.first.workAt!;
    await tester.pumpAndSettle();
    final back = find.widgetWithText(CheckRow, 'Back flat');
    await tester.scrollUntilVisible(back, 100, scrollable: find.byType(Scrollable).first);
    expect(find.descendant(of: back, matching: find.text('Not checked')), findsOneWidget);
  });

  testWidgets('no overflow at phone width', (tester) async {
    await _show(tester, leaning, 'Barbell Curl');
    playback.position.value = leaning.reps[1].workAt!;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('plank shows hold time and blocks', (tester) async {
    final plank = _analysis('Plank', () => trackOf([for (var i = 0; i * 0.033 <= 25; i++) plankBody()]));
    await _show(tester, plank, 'Plank');
    expect(find.text('PLANK'), findsOneWidget);
    expect(find.text('Held 25 s, 100% in good form'), findsOneWidget);
    expect(find.byType(RepCard), findsNWidgets(3), reason: '0–10, 10–20 and 20–25 s');
    expect(find.text('0–10 s'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
