import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/core/database/app_database.dart';
import 'package:myfit_tracker/features/backup/backup_service.dart';
import 'package:myfit_tracker/features/form_coach/analysis/form_analysis_repository.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analysis.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analyzer.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/set_tracks.dart';
import '../helpers/test_db.dart';

SetAnalysis _analysis({double lowerS = 2}) => analyzeSet(
  exercise: 'Barbell Curl',
  program: allFormPrograms.firstWhere((p) => p.exercise == 'Barbell Curl'),
  track: curlTrack(reps: [for (var i = 0; i < 3; i++) CurlRep(lowerS: lowerS)]),
  heightCm: 175,
);

Future<int> _exerciseId(AppDatabase db, String name) async =>
    (await db.db.query('exercises', where: 'name = ?', whereArgs: [name])).single['id'] as int;

void main() {
  late AppDatabase db;
  setUp(() async => db = await openTestDatabase());
  tearDown(() => db.close());

  test('save, list newest first, get, delete', () async {
    final repo = FormAnalysisRepository(db);
    final curl = await _exerciseId(db, 'Barbell Curl');
    final older = await repo.save(curl, _analysis(), at: DateTime(2026, 12, 1, 9));
    final newer = await repo.save(curl, _analysis(lowerS: 0.6), at: DateTime(2026, 12, 10, 9));

    final list = await repo.listFor(curl);
    expect(list.map((s) => s.id), [newer, older]);
    expect(list.first.createdAt, DateTime(2026, 12, 10, 9));
    expect(list.first.analysis.score, lessThan(100));
    expect(list.first.analysis.series, isNull);

    final got = await repo.get(older);
    expect(got!.exerciseId, curl);
    expect(got.analysis.score, 100);

    await repo.delete(older);
    expect(await repo.get(older), isNull);
    expect(await repo.listFor(curl), hasLength(1));
  });

  test('deleting an exercise deletes its breakdowns', () async {
    final id = await db.db.insert('exercises', {
      'name': 'My Move',
      'muscle': 'Arms',
      'equipment': 'Other',
      'is_custom': 1,
    });
    final repo = FormAnalysisRepository(db);
    await repo.save(id, _analysis());
    await db.db.delete('exercises', where: 'id = ?', whereArgs: [id]);
    expect(await repo.listFor(id), isEmpty);
  });

  test('upgrade from v4 creates the table', () async {
    final path = tempDatabasePath('v4');
    var current = await openTestDatabase(path: path);
    await current.close();
    final raw = await testDatabaseFactory.openDatabase(path);
    await raw.execute('DROP TABLE form_analyses');
    await raw.setVersion(4);
    await raw.close();

    current = await openTestDatabase(path: path);
    final repo = FormAnalysisRepository(current);
    final curl = await _exerciseId(current, 'Barbell Curl');
    await repo.save(curl, _analysis());
    expect(await repo.listFor(curl), hasLength(1));
    await current.close();
  });

  test('backup includes breakdowns; older backups still restore', () async {
    final curl = await _exerciseId(db, 'Barbell Curl');
    await FormAnalysisRepository(db).save(curl, _analysis(lowerS: 0.6));
    final data = jsonDecode(await BackupService(db).exportJson()) as Map<String, dynamic>;

    final other = await openTestDatabase();
    await BackupService(other).import(jsonDecode(jsonEncode(data)));
    final restored = await FormAnalysisRepository(other).listFor(curl);
    expect(restored, hasLength(1));
    expect(restored.single.analysis.headline.en, startsWith('Lower slower'));

    // A backup made before breakdowns existed.
    data['schemaVersion'] = 4;
    (data['tables'] as Map).remove('form_analyses');
    final check = BackupService.validate(jsonDecode(jsonEncode(data)), await BackupService(other).columns());
    expect(check.errors, isEmpty);
    await BackupService(other).import(jsonDecode(jsonEncode(data)));
    expect(await FormAnalysisRepository(other).listFor(curl), isEmpty);
    await other.close();
  });
}
