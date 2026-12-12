import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/core/database/app_database.dart';
import 'package:myfit_tracker/core/providers/core_providers.dart';
import 'package:myfit_tracker/features/exercises/exercise_repository.dart';
import 'package:myfit_tracker/features/workout/models.dart';
import 'package:myfit_tracker/features/workout/session_controller.dart';
import 'package:myfit_tracker/features/workout/session_repository.dart';

import '../helpers/test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer c;
  late SessionRepository sessions;
  late int sessionId;

  Future<SessionExercise> start(String exercise) async {
    sessionId = await sessions.startEmpty(date: '2026-11-03');
    final e = (await ExerciseRepository(db).all()).firstWhere((x) => x.name == exercise);
    await sessions.addExercise(sessionId, e);
    await c.read(sessionControllerProvider.future);
    return c.read(sessionControllerProvider).value!.exercises.single;
  }

  Future<List<SetLog>> sets() async => (await sessions.byId(sessionId))!.exercises.single.sets;

  setUp(() async {
    db = await openTestDatabase();
    c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    sessions = SessionRepository(db);
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  test('logFromBreakdown fills the empty set', () async {
    final e = await start('Barbell Curl');
    expect(e.sets, hasLength(3));
    await sessions.updateSetValues(e.sets.first.id, const SetValues(weightKg: 20));
    await c.read(sessionControllerProvider.notifier).logFromBreakdown(e.id, reps: 8).then((m) => expect(m, isNull));
    final s = await sets();
    expect(s.first.reps, 8);
    expect(s.first.weightKg, 20);
    expect(s[1].reps, isNull);
  });

  test('logFromBreakdown adds a set when all are filled', () async {
    final e = await start('Barbell Curl');
    for (final set in e.sets) {
      await sessions.updateSetValues(set.id, const SetValues(weightKg: 20, reps: 10));
    }
    expect(await c.read(sessionControllerProvider.notifier).logFromBreakdown(e.id, reps: 6), isNull);
    final s = await sets();
    expect(s, hasLength(4));
    expect(s.last.reps, 6);
  });

  test('logFromBreakdown logs seconds for holds', () async {
    final e = await start('Plank');
    expect(await c.read(sessionControllerProvider.notifier).logFromBreakdown(e.id, seconds: 32), isNull);
    expect((await sets()).first.durationSeconds, 32);
  });
}
