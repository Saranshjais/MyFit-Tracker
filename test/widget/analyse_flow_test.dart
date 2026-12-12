import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myfit_tracker/core/database/app_database.dart';
import 'package:myfit_tracker/core/providers/core_providers.dart';
import 'package:myfit_tracker/features/exercises/exercise_repository.dart';
import 'package:myfit_tracker/features/form_coach/analysis/form_analysis_repository.dart';
import 'package:myfit_tracker/features/form_coach/analysis/pose_track.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analysis.dart';
import 'package:myfit_tracker/features/form_coach/device/video_pose_tracker.dart';
import 'package:myfit_tracker/features/form_coach/screens/breakdown/breakdown_playback.dart';
import 'package:myfit_tracker/features/form_coach/screens/analyse_setup_sheet.dart';
import 'package:myfit_tracker/features/profile/user_profile.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_playback.dart';
import '../helpers/set_tracks.dart';

/// Hands back a ready-made track after reporting some progress; can be
/// told to wait until cancelled.
class FakeTracker extends VideoPoseTracker {
  FakeTracker(this.result, {this.waitForCancel = false})
    : super(source: () => throw UnimplementedError(), detector: (_) => throw UnimplementedError());
  final PoseTrack result;
  final bool waitForCancel;
  final paths = <String>[];
  TrackAccuracy? accuracy;

  @override
  Future<PoseTrack> track(
    String path, {
    required TrackAccuracy accuracy,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    paths.add(path);
    this.accuracy = accuracy;
    onProgress?.call(21, 238);
    if (waitForCancel) {
      while (!(isCancelled?.call() ?? false)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      throw TrackingCancelled();
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return result;
  }
}

class FailingRepository extends FormAnalysisRepository {
  FailingRepository(super.db);
  @override
  Future<int> save(int exerciseId, SetAnalysis a, {DateTime? at}) async => throw Exception('disk full');
}

class FakePicker implements VideoPicker {
  FakePicker(this.path);
  final String? path;
  @override
  Future<String?> pick() async => path;
}

Future<int> _exerciseId(AppDatabase db, String name) async =>
    (await ExerciseRepository(db).all()).firstWhere((e) => e.name == name).id;

Future<void> _go(WidgetTester tester, String location) async {
  GoRouter.of(tester.element(find.byType(Scaffold).first)).push(location);
  await tester.pumpAndSettle();
}

Future<AppDatabase> _start(
  WidgetTester tester, {
  FakeTracker? tracker,
  UserProfile profile = const UserProfile(name: 'Saransh', heightCm: 175),
  Future<void> Function(AppDatabase db)? seed,
}) => pumpApp(
  tester,
  profile: profile,
  seed: seed,
  overrides: [
    videoPickerProvider.overrideWithValue(FakePicker('/tmp/curls.mp4')),
    breakdownPlaybackFactoryProvider.overrideWithValue((_) => FakePlayback(const Duration(seconds: 10))),
    videoPoseTrackerProvider.overrideWithValue(
      tracker ?? FakeTracker(curlTrack(reps: const [CurlRep(), CurlRep(), CurlRep()])),
    ),
  ],
);

Future<void> _openSetup(WidgetTester tester, AppDatabase db, String exercise) async {
  await _go(tester, '/workout/exercise/${await _exerciseId(db, exercise)}');
  await tester.scrollUntilVisible(find.text('Analyse a set'), 200);
  await tester.tap(find.text('Analyse a set'));
  await tester.pumpAndSettle();
}

/// Lets the fake tracker and the analysis finish.
Future<void> _finish(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('every exercise offers Analyse a set', (tester) async {
    late int custom;
    final db = await _start(
      tester,
      seed: (db) async {
        custom = await db.db.insert('exercises', {
          'name': 'My Move',
          'muscle': 'Arms',
          'equipment': 'Other',
          'is_custom': 1,
        });
      },
    );
    await _go(tester, '/workout/exercise/${await _exerciseId(db, 'Barbell Curl')}');
    await tester.scrollUntilVisible(find.text('Analyse a set'), 200);
    expect(find.text('Analyse a set'), findsOneWidget);
    await _go(tester, '/workout/exercise/$custom');
    await tester.scrollUntilVisible(find.text('Analyse a set'), 200);
    expect(find.text('Analyse a set'), findsOneWidget);
  });

  testWidgets('setup is pre-filled with the profile height', (tester) async {
    final db = await _start(tester);
    await _openSetup(tester, db, 'Barbell Curl');
    expect(find.widgetWithText(TextFormField, '175'), findsOneWidget);
    expect(find.text('Record a set'), findsOneWidget);
    expect(find.text('Pick a video'), findsOneWidget);
    expect(find.text('Best'), findsOneWidget);
    expect(find.text('Faster'), findsOneWidget);
  });

  testWidgets('picking a video runs the analysis and shows the breakdown', (tester) async {
    final tracker = FakeTracker(curlTrack(reps: const [CurlRep(), CurlRep(), CurlRep()]));
    final db = await _start(tester, tracker: tracker);
    await _openSetup(tester, db, 'Barbell Curl');
    await tester.tap(find.text('Faster'));
    await tester.tap(find.text('Pick a video'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.textContaining('Tracking 33 points'), findsOneWidget);
    expect(find.textContaining('frame 21 of 238'), findsOneWidget);
    await _finish(tester);
    expect(find.text('BARBELL CURL'), findsOneWidget);
    expect(find.text('100'), findsWidgets);
    expect(tracker.paths, ['/tmp/curls.mp4']);
    expect(tracker.accuracy, TrackAccuracy.faster);
    final saved = await tester.runAsync(
      () async => FormAnalysisRepository(db).listFor(await _exerciseId(db, 'Barbell Curl')),
    );
    expect(saved, hasLength(1));
  });

  testWidgets('a breakdown that cannot be saved is still shown', (tester) async {
    final db = await pumpApp(
      tester,
      profile: const UserProfile(name: 'Saransh', heightCm: 175),
      overrides: [
        videoPickerProvider.overrideWithValue(FakePicker('/tmp/curls.mp4')),
        breakdownPlaybackFactoryProvider.overrideWithValue((_) => FakePlayback(const Duration(seconds: 10))),
        videoPoseTrackerProvider.overrideWithValue(FakeTracker(curlTrack(reps: const [CurlRep(), CurlRep()]))),
        formAnalysisRepositoryProvider.overrideWith((ref) => FailingRepository(ref.watch(databaseProvider))),
      ],
    );
    await _openSetup(tester, db, 'Barbell Curl');
    await tester.tap(find.text('Pick a video'));
    await tester.pump();
    await _finish(tester);
    expect(find.text('BARBELL CURL'), findsOneWidget);
    expect(find.textContaining('could not be saved'), findsOneWidget);
  });

  testWidgets('cancelling returns to the exercise and deletes the picker copy', (tester) async {
    final copy = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('myfit_');
      await Directory('${dir.path}/cache/file_picker/1').create(recursive: true);
      return File('${dir.path}/cache/file_picker/1/curls.mp4').writeAsString('x');
    });
    final db = await pumpApp(
      tester,
      profile: const UserProfile(name: 'Saransh', heightCm: 175),
      overrides: [
        videoPickerProvider.overrideWithValue(FakePicker(copy!.path)),
        breakdownPlaybackFactoryProvider.overrideWithValue((_) => FakePlayback(const Duration(seconds: 10))),
        videoPoseTrackerProvider.overrideWithValue(
          FakeTracker(curlTrack(reps: const [CurlRep()]), waitForCancel: true),
        ),
      ],
    );
    await _openSetup(tester, db, 'Barbell Curl');
    await tester.tap(find.text('Pick a video'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('Cancel'));
    await _finish(tester);
    expect(find.textContaining('Tracking 33 points'), findsNothing);
    expect(find.text('Analyse a set'), findsOneWidget);
    expect(await tester.runAsync(copy.exists), isFalse);
  });

  testWidgets('missing height asks and saves to profile', (tester) async {
    final db = await _start(tester, profile: const UserProfile(name: 'Saransh'));
    await _openSetup(tester, db, 'Barbell Curl');
    expect(find.text('Save to my profile'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Height'), '180');
    await tester.tap(find.text('Pick a video'));
    await tester.pump();
    await _finish(tester);
    final profile = await tester.runAsync(() => ProfileRepository(db).load());
    expect(profile!.heightCm, 180);
  });
}
