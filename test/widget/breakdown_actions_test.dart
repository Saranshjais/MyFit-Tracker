import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myfit_tracker/core/database/app_database.dart';
import 'package:myfit_tracker/features/exercises/exercise.dart';
import 'package:myfit_tracker/features/exercises/exercise_repository.dart';
import 'package:myfit_tracker/features/form_coach/analysis/form_analysis_repository.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analysis.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analyzer.dart';
import 'package:myfit_tracker/features/form_coach/device/coach_voice.dart';
import 'package:myfit_tracker/features/form_coach/device/screen_recorder.dart';
import 'package:myfit_tracker/features/form_coach/engine/phrases.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';
import 'package:myfit_tracker/features/form_coach/screens/breakdown/breakdown_playback.dart';
import 'package:myfit_tracker/features/form_coach/screens/breakdown_models.dart';
import 'package:myfit_tracker/features/form_coach/screens/breakdown_screen.dart';
import 'package:myfit_tracker/features/form_coach/screens/form_video_screen.dart';
import 'package:myfit_tracker/features/profile/user_profile.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_playback.dart';
import '../helpers/set_tracks.dart';

class FakeRecorder implements ScreenRecorder {
  var starts = 0;
  var stops = 0;

  @override
  Future<String?> start({required bool withSound}) async {
    starts++;
    return null;
  }

  @override
  Future<String?> stop() async {
    stops++;
    return '/not-on-disk/breakdown.mp4';
  }

  void Function(String? path)? stoppedElsewhere;

  @override
  set onStoppedElsewhere(void Function(String? path)? callback) => stoppedElsewhere = callback;

  @override
  Future<void> keepScreenOn(bool on) async {}
}

class FakeVoice implements CoachVoice {
  final said = <String>[];
  @override
  Future<bool> setLanguage(CoachLanguage language) async => true;
  @override
  Future<void> say(String text) async => said.add(text);
  @override
  Future<void> stop() async {}
}

SetAnalysis _fastLowering() => analyzeSet(
  exercise: 'Barbell Curl',
  program: allFormPrograms.firstWhere((p) => p.exercise == 'Barbell Curl'),
  track: curlTrack(reps: [for (var i = 0; i < 3; i++) const CurlRep(lowerS: 0.6)]),
  heightCm: 175,
);

late FakePlayback playback;
late FakeRecorder recorder;
late FakeVoice voice;

Future<AppDatabase> _start(WidgetTester tester, {bool canRecord = true, Future<void> Function(AppDatabase)? seed}) {
  recorder = FakeRecorder();
  voice = FakeVoice();
  return pumpApp(
    tester,
    profile: const UserProfile(name: 'S', heightCm: 175),
    seed: seed,
    overrides: [
      breakdownPlaybackFactoryProvider.overrideWithValue((_) => playback),
      screenRecorderProvider.overrideWithValue(recorder),
      screenRecordingSupportedProvider.overrideWithValue(canRecord),
      coachVoiceFactoryProvider.overrideWithValue(() => voice),
    ],
  );
}

Future<Exercise> _exercise(WidgetTester tester, AppDatabase db, String name) async =>
    (await tester.runAsync(() async => (await ExerciseRepository(db).all()).firstWhere((e) => e.name == name)))!;

Future<void> _push(WidgetTester tester, String location, {Object? extra}) async {
  GoRouter.of(tester.element(find.byType(Scaffold).first)).push(location, extra: extra);
  await tester.pumpAndSettle();
}

void main() {
  final analysis = _fastLowering();

  testWidgets('Save video records one playthrough', (tester) async {
    playback = FakePlayback(analysis.duration);
    final db = await _start(tester);
    final curl = await _exercise(tester, db, 'Barbell Curl');
    await _push(
      tester,
      '/breakdown/view',
      extra: BreakdownView(exercise: curl, analysis: analysis, videoPath: '/tmp/set.mp4'),
    );
    await tester.tap(find.byTooltip('Save video'));
    await tester.pumpAndSettle();
    expect(recorder.starts, 1);
    expect(playback.seeks.last, Duration.zero);
    expect(playback.playing.value, isTrue);
    expect(find.byTooltip('Pause'), findsNothing, reason: 'controls are hidden while recording');

    playback.position.value = analysis.duration;
    await tester.pumpAndSettle();
    expect(recorder.stops, 1);
    expect(find.byType(FormVideoScreen), findsOneWidget);
  });

  testWidgets('leaving while recording stops the recorder', (tester) async {
    playback = FakePlayback(analysis.duration);
    final db = await _start(tester);
    final curl = await _exercise(tester, db, 'Barbell Curl');
    await _push(
      tester,
      '/breakdown/view',
      extra: BreakdownView(exercise: curl, analysis: analysis, videoPath: '/tmp/set.mp4'),
    );
    await tester.tap(find.byTooltip('Save video'));
    await tester.pumpAndSettle();
    expect(recorder.starts, 1);
    GoRouter.of(tester.element(find.byType(BreakdownScreen))).pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(recorder.stops, 1);
    expect(recorder.stoppedElsewhere, isNull, reason: 'the callback is cleared');
  });

  testWidgets('a video the app made is deleted when the breakdown closes', (tester) async {
    playback = FakePlayback(analysis.duration);
    final db = await _start(tester);
    final curl = await _exercise(tester, db, 'Barbell Curl');
    final files = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('myfit_video_');
      final own = await File('${dir.path}/recorded.mp4').writeAsString('x');
      final gallery = await File('${dir.path}/gallery.mp4').writeAsString('x');
      return (own: own, gallery: gallery);
    });
    for (final (file, delete) in [(files!.own, true), (files.gallery, false)]) {
      await _push(
        tester,
        '/breakdown/view',
        extra: BreakdownView(exercise: curl, analysis: analysis, videoPath: file.path, deleteVideoWhenDone: delete),
      );
      GoRouter.of(tester.element(find.byType(BreakdownScreen))).pop();
      await tester.pumpAndSettle();
    }
    expect(await tester.runAsync(files.own.exists), isFalse);
    expect(await tester.runAsync(files.gallery.exists), isTrue);
  });

  testWidgets('Save video is hidden without screen recording', (tester) async {
    playback = FakePlayback(analysis.duration);
    final db = await _start(tester, canRecord: false);
    final curl = await _exercise(tester, db, 'Barbell Curl');
    await _push(
      tester,
      '/breakdown/view',
      extra: BreakdownView(exercise: curl, analysis: analysis, videoPath: '/tmp/set.mp4'),
    );
    expect(find.byType(BreakdownScreen), findsOneWidget);
    expect(find.byTooltip('Save video'), findsNothing);
  });

  testWidgets('speaker reads score and fix', (tester) async {
    playback = FakePlayback(analysis.duration);
    final db = await _start(tester);
    final curl = await _exercise(tester, db, 'Barbell Curl');
    await _push(
      tester,
      '/breakdown/view',
      extra: BreakdownView(exercise: curl, analysis: analysis, videoPath: '/tmp/set.mp4'),
    );
    await tester.tap(find.byTooltip('Read it out'));
    await tester.pumpAndSettle();
    expect(voice.said.single, startsWith('${analysis.score} out of 100.'));
    expect(voice.said.single, contains('Lower slower'));
  });

  testWidgets('exercise page shows the last breakdown', (tester) async {
    playback = FakePlayback(analysis.duration);
    final clean = analyzeSet(
      exercise: 'Barbell Curl',
      program: allFormPrograms.firstWhere((p) => p.exercise == 'Barbell Curl'),
      track: curlTrack(reps: const [CurlRep(), CurlRep()]),
      heightCm: 175,
    );
    late int curlId;
    final db = await _start(
      tester,
      seed: (db) async {
        curlId = (await ExerciseRepository(db).all()).firstWhere((e) => e.name == 'Barbell Curl').id;
        final repo = FormAnalysisRepository(db);
        await repo.save(curlId, clean, at: DateTime(2026, 10, 20));
        await repo.save(curlId, analysis, at: DateTime(2026, 11, 1));
      },
    );
    await _push(tester, '/workout/exercise/$curlId');
    await tester.scrollUntilVisible(find.text('Set breakdowns'), 200);
    expect(find.text('${analysis.score}'), findsWidgets);
    final latest = find.byKey(const ValueKey('breakdown-latest'));
    await tester.scrollUntilVisible(latest, 100);
    await tester.tap(latest);
    await tester.pumpAndSettle();
    expect(find.text(analysis.headline.en), findsOneWidget);
    expect(db, isNotNull);
  });
}
