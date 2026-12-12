import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myfit_tracker/features/exercises/exercise_repository.dart';
import 'package:myfit_tracker/features/form_coach/screens/record_set_screen.dart';

import '../helpers/app_harness.dart';

class FailingStopCamera implements SetCamera {
  var started = false;
  @override
  Future<void> open() async {}
  @override
  Widget buildPreview() => const ColoredBox(color: Color(0xFF333333));
  @override
  Size? get previewSize => const Size(720, 1280);
  @override
  bool get canSwitch => false;
  @override
  Future<void> switchCamera() async {}
  @override
  Future<void> startRecording() async => started = true;
  @override
  Future<String> stopRecording() async => throw const SetCameraException('The video could not be saved.');
  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets('a failed stop leaves a way out', (tester) async {
    final camera = FailingStopCamera();
    final db = await pumpApp(tester, overrides: [setCameraFactoryProvider.overrideWithValue(() => camera)]);
    final curl = await tester.runAsync(
      () async => (await ExerciseRepository(db).all()).firstWhere((e) => e.name == 'Barbell Curl'),
    );
    GoRouter.of(tester.element(find.byType(Scaffold).first)).push('/breakdown/record', extra: curl);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Start recording'));
    await tester.pump(const Duration(seconds: 4));
    expect(camera.started, isTrue);
    await tester.tap(find.bySemanticsLabel('Stop recording'));
    await tester.pump();
    await tester.pump();
    expect(find.text('The video could not be saved.'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordSetScreen), findsNothing);
  });
}
