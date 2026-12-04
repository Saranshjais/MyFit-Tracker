import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myfit_tracker/core/database/app_database.dart';
import 'package:myfit_tracker/features/exercises/exercise.dart';
import 'package:myfit_tracker/features/exercises/exercise_repository.dart';
import 'package:myfit_tracker/features/form_coach/device/coach_voice.dart';
import 'package:myfit_tracker/features/form_coach/device/pose_camera.dart';
import 'package:myfit_tracker/features/form_coach/device/screen_recorder.dart';
import 'package:myfit_tracker/features/form_coach/engine/phrases.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';
import 'package:myfit_tracker/features/form_coach/programs/common_checks.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';
import 'package:myfit_tracker/features/form_coach/screens/form_coach_screen.dart';
import 'package:myfit_tracker/features/form_coach/screens/form_video_screen.dart';
import 'package:myfit_tracker/features/form_coach/screens/skeleton_painter.dart';
import 'package:myfit_tracker/features/settings/app_settings.dart';

import '../helpers/app_harness.dart';
import '../helpers/pose_bodies.dart';

/// Plays recorded poses instead of using the camera.
class FakePoseCamera implements PoseCamera {
  PoseListener? _listener;
  bool running = false;
  int starts = 0;
  Duration _t = Duration.zero;

  void show(Map<Joint, Landmark>? body, {int frames = 1}) {
    for (var i = 0; i < frames; i++) {
      _t += poseFrameGap;
      _listener?.call(body == null ? null : PoseFrame(landmarks: body, imageSize: poseImageSize, time: _t), _t);
    }
  }

  @override
  Future<void> start(PoseListener onPose) async {
    _listener = onPose;
    running = true;
    starts++;
  }

  @override
  Future<void> stop() async => running = false;

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> dispose() async {
    running = false;
    _listener = null;
  }

  @override
  Size? get pictureSize => poseImageSize;

  @override
  bool get mirrored => true;

  @override
  bool get canSwitch => false;

  @override
  Widget buildPreview() => const ColoredBox(color: Color(0xFF333333));
}

class FakeCoachVoice implements CoachVoice {
  FakeCoachVoice({this.hasHindi = true});
  final bool hasHindi;
  final said = <String>[];
  CoachLanguage? language;

  @override
  Future<bool> setLanguage(CoachLanguage l) async {
    language = l;
    return l == CoachLanguage.english || hasHindi;
  }

  @override
  Future<void> say(String text) async => said.add(text);

  @override
  Future<void> stop() async {}
}

class FakeRecorder implements ScreenRecorder {
  bool recording = false;
  bool screenOn = false;
  static const file = '/not-on-disk/myfit-form.mp4';

  @override
  Future<String?> start({required bool withSound}) async {
    recording = true;
    return null;
  }

  @override
  Future<String?> stop() async {
    recording = false;
    return file;
  }

  @override
  set onStoppedElsewhere(void Function(String? path)? callback) {}

  @override
  Future<void> keepScreenOn(bool on) async => screenOn = on;
}

class FakeGallery implements VideoGallery {
  final saved = <String>[];
  final shared = <String>[];

  @override
  Future<String?> save(String path) async {
    saved.add(path);
    return null;
  }

  @override
  Future<void> share(String path, {required String text}) async => shared.add(path);
}

class _Rig {
  _Rig({FakeCoachVoice? voice}) : voice = voice ?? FakeCoachVoice();
  final camera = FakePoseCamera();
  final FakeCoachVoice voice;
  final recorder = FakeRecorder();
  final gallery = FakeGallery();

  List<Override> get overrides => [
    poseCameraFactoryProvider.overrideWithValue(() => camera),
    coachVoiceFactoryProvider.overrideWithValue(() => voice),
    screenRecorderProvider.overrideWithValue(recorder),
    videoGalleryProvider.overrideWithValue(gallery),
  ];
}

Future<int> _exerciseId(AppDatabase db, String name) async =>
    (await ExerciseRepository(db).all()).firstWhere((e) => e.name == name).id;

Future<void> _go(WidgetTester tester, String location) async {
  GoRouter.of(tester.element(find.byType(Scaffold).first)).push(location);
  await tester.pumpAndSettle();
}

Set<Joint> _redJoints(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((w) => w.painter)
    .whereType<SkeletonPainter>()
    .single
    .faultJoints;

void main() {
  final squat = allFormPrograms.firstWhere((p) => p.exercise == 'Squat');

  testWidgets('the coach sets up, then points at the joint to fix, in Hindi and out loud', (tester) async {
    final rig = _Rig();
    final db = await pumpApp(tester, overrides: rig.overrides);
    await _go(tester, '/form-check/${await _exerciseId(db, 'Squat')}');

    expect(find.text('Squat'), findsOneWidget);
    expect(find.text(squat.setup.en), findsOneWidget);
    expect(rig.camera.running, isTrue);
    expect(rig.recorder.screenOn, isTrue);

    rig.camera.show(sideBody(), frames: 30);
    await tester.pump();
    expect(find.text(CoachPhrases.ready.en), findsOneWidget);
    expect(rig.voice.said, [CoachPhrases.ready.en]);

    final container = ProviderScope.containerOf(tester.element(find.byType(FormCoachScreen)));
    await container.read(settingsProvider.notifier).update((s) => s.copyWith(coachLanguage: CoachLanguage.hindi));
    await tester.pump();
    expect(rig.voice.language, CoachLanguage.hindi);

    // Long enough for "ready" to finish being said before the fix is spoken.
    rig.camera.show(sideBody(heelLift: 40), frames: 120);
    await tester.pump();
    expect(find.text(Cues.heelsDown.hi), findsOneWidget);
    expect(rig.voice.said.last, Cues.heelsDown.hi);
    expect(_redJoints(tester), {Joint.leftHeel});

    // Muted: the fix is still shown, nothing is said.
    await tester.tap(find.byTooltip('Mute coach'));
    await tester.pump();
    expect(container.read(settingsProvider).coachVoice, isFalse);
    final saidBefore = rig.voice.said.length;
    rig.camera.show(sideBody(), frames: 60);
    await tester.pump();
    expect(find.text(CoachPhrases.goodFix.hi), findsOneWidget);
    expect(_redJoints(tester), isEmpty);
    expect(rig.voice.said, hasLength(saidBefore));

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(FormCoachScreen), findsNothing);
    expect(rig.camera.running, isFalse);
    expect(rig.recorder.screenOn, isFalse);
  });

  testWidgets('a recorded form check can be saved to the gallery', (tester) async {
    final rig = _Rig();
    final db = await pumpApp(tester, overrides: rig.overrides);
    await _go(tester, '/form-check/${await _exerciseId(db, 'Push-up')}');

    await tester.tap(find.byKey(const Key('record-button')));
    await tester.pumpAndSettle();
    expect(find.text('Record your form check'), findsOneWidget);
    await tester.tap(find.text('Start recording'));
    await tester.pump();
    await tester.pump();
    expect(rig.recorder.recording, isTrue);
    expect(find.text('00:00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('00:03'), findsOneWidget);

    await tester.tap(find.byKey(const Key('record-button')));
    await tester.pumpAndSettle();
    expect(rig.recorder.recording, isFalse);
    expect(find.byType(FormVideoScreen), findsOneWidget);
    expect(rig.camera.running, isFalse, reason: 'camera rests while reviewing');

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(rig.gallery.saved, [FakeRecorder.file]);
    expect(find.text('Saved'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Share'));
    await tester.pumpAndSettle();
    expect(rig.gallery.shared, [FakeRecorder.file]);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(FormCoachScreen), findsOneWidget);
    expect(rig.camera.starts, 2, reason: 'camera back on after the review');
  });

  testWidgets('leaving an unsaved video asks first', (tester) async {
    final rig = _Rig();
    final db = await pumpApp(tester, overrides: rig.overrides);
    await _go(tester, '/form-check/${await _exerciseId(db, 'Plank')}');
    await tester.tap(find.byKey(const Key('record-button')));
    await tester.pumpAndSettle();
    if (find.text('Start recording').evaluate().isNotEmpty) {
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const Key('record-button')));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.byType(FormVideoScreen), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete video'));
    await tester.pumpAndSettle();
    expect(find.byType(FormVideoScreen), findsNothing);
    expect(rig.gallery.saved, isEmpty);
  });

  testWidgets('without a Hindi voice the coach says so and shows text only', (tester) async {
    final voice = FakeCoachVoice(hasHindi: false);
    final rig = _Rig(voice: voice);
    final db = await pumpApp(
      tester,
      overrides: rig.overrides,
      seed: (db) =>
          SettingsRepository(db).save(const AppSettings(onboardingCompleted: true, coachLanguage: CoachLanguage.hindi)),
    );
    await _go(tester, '/form-check/${await _exerciseId(db, 'Squat')}');
    expect(find.textContaining('No Hindi voice on this phone'), findsOneWidget);
    rig.camera.show(sideBody(), frames: 30);
    await tester.pump();
    expect(find.text(CoachPhrases.ready.hi), findsOneWidget);
    expect(voice.said, isEmpty);
  });

  testWidgets('the exercise page offers a form check for bundled exercises only', (tester) async {
    final rig = _Rig();
    final db = await pumpApp(tester, overrides: rig.overrides);
    final customId = await ExerciseRepository(db)
        .create(const Exercise(id: 0, name: 'My stretch', muscle: 'Core', equipment: 'Other', isCustom: true));

    await _go(tester, '/workout/exercise/${await _exerciseId(db, 'Lateral Raise')}');
    expect(find.text('Check my form'), findsOneWidget);
    await tester.tap(find.text('Check my form'));
    await tester.pumpAndSettle();
    expect(find.byType(FormCoachScreen), findsOneWidget);
    expect(find.text('Lateral Raise'), findsOneWidget);
    await tester.tap(find.byTooltip('What the coach checks'));
    await tester.pumpAndSettle();
    expect(find.text('What the coach checks'), findsOneWidget);
    expect(find.text(Cues.stopAtShoulder.en), findsOneWidget);
    Navigator.of(tester.element(find.text('What the coach checks'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await _go(tester, '/workout/exercise/$customId');
    expect(find.text('My stretch'), findsOneWidget);
    expect(find.text('Check my form'), findsNothing);
  });

  testWidgets('the coach language is chosen in settings', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('English · voice on'), findsOneWidget);
    await tester.ensureVisible(find.text('Form Coach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Form Coach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(CoachLanguage.hindi.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speak corrections'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.text('Speak corrections')));
    expect(container.read(settingsProvider).coachLanguage, CoachLanguage.hindi);
    expect(container.read(settingsProvider).coachVoice, isFalse);
  });

  Future<void> setLifecycle(WidgetTester tester, List<AppLifecycleState> states) async {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
  }

  const leave = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
  const comeBack = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

  Future<void> startRecording(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('record-button')));
    await tester.pumpAndSettle();
    if (find.text('Start recording').evaluate().isNotEmpty) {
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('leaving the app stops recording; the video opens on return', (tester) async {
    final rig = _Rig();
    final db = await pumpApp(tester, overrides: rig.overrides);
    await _go(tester, '/form-check/${await _exerciseId(db, 'Squat')}');
    await startRecording(tester);
    expect(rig.recorder.recording, isTrue);

    await setLifecycle(tester, leave);
    expect(rig.recorder.recording, isFalse, reason: 'other apps must never be recorded');
    expect(rig.camera.running, isFalse);
    expect(find.byType(FormVideoScreen), findsNothing);

    await setLifecycle(tester, comeBack);
    await tester.pumpAndSettle();
    expect(find.byType(FormVideoScreen), findsOneWidget);
    expect(rig.camera.running, isFalse, reason: 'camera rests while reviewing');
  });

  testWidgets('a quick pause and resume reopens the camera once, with fresh coaching', (tester) async {
    final rig = _Rig();
    final db = await pumpApp(tester, overrides: rig.overrides);
    await _go(tester, '/form-check/${await _exerciseId(db, 'Squat')}');
    rig.camera.show(sideBody(), frames: 30);
    await tester.pump();
    expect(find.text(CoachPhrases.ready.en), findsOneWidget);

    await setLifecycle(tester, leave);
    await setLifecycle(tester, comeBack);
    await tester.pumpAndSettle();
    expect(rig.camera.running, isTrue);
    expect(rig.camera.starts, 2);
    // Coaching starts over: set-up again, then "ready" again.
    expect(find.text(squat.setup.en), findsOneWidget);
    rig.camera.show(sideBody(), frames: 30);
    await tester.pump();
    expect(find.text(CoachPhrases.ready.en), findsOneWidget);
  });
}
