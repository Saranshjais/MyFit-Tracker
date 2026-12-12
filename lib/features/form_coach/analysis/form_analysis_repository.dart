import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers/core_providers.dart';
import 'set_analysis.dart';

/// A breakdown kept in the database (numbers only, no video).
@immutable
class SavedAnalysis {
  const SavedAnalysis({required this.id, required this.exerciseId, required this.createdAt, required this.analysis});
  final int id;
  final int exerciseId;
  final DateTime createdAt;
  final SetAnalysis analysis;
}

class FormAnalysisRepository {
  FormAnalysisRepository(this._db);
  final AppDatabase _db;
  Database get _d => _db.db;

  static const _table = 'form_analyses';

  Future<int> save(int exerciseId, SetAnalysis a, {DateTime? at}) => _d.insert(_table, {
    'exercise_id': exerciseId,
    'created_at': (at ?? DateTime.now()).toIso8601String(),
    'kind': a.kind.name,
    'view': a.view?.name,
    'reps': a.reps.length,
    'score': a.score.clamp(0, 100),
    'duration_ms': a.duration.inMilliseconds,
    'summary_json': jsonEncode(a.toJson()),
  });

  /// Newest first.
  Future<List<SavedAnalysis>> listFor(int exerciseId) async {
    final rows = await _d.query(
      _table,
      where: 'exercise_id = ?',
      whereArgs: [exerciseId],
      orderBy: 'created_at DESC, id DESC',
    );
    return [for (final r in rows) ?_read(r)];
  }

  Future<SavedAnalysis?> get(int id) async {
    final rows = await _d.query(_table, where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _read(rows.single);
  }

  Future<void> delete(int id) => _d.delete(_table, where: 'id = ?', whereArgs: [id]);

  /// Null for a row that can't be read (e.g. edited by hand).
  static SavedAnalysis? _read(Map<String, Object?> r) {
    try {
      return SavedAnalysis(
        id: r['id'] as int,
        exerciseId: r['exercise_id'] as int,
        createdAt: DateTime.parse(r['created_at'] as String),
        analysis: SetAnalysis.fromJson(jsonDecode(r['summary_json'] as String) as Map<String, Object?>),
      );
    } catch (e) {
      debugPrint('Skipping unreadable breakdown ${r['id']}: $e');
      return null;
    }
  }
}

final formAnalysisRepositoryProvider = Provider((ref) => FormAnalysisRepository(ref.watch(databaseProvider)));

/// Saved breakdowns of one exercise, newest first.
final breakdownsForExerciseProvider = FutureProvider.family<List<SavedAnalysis>, int>((ref, exerciseId) {
  ref.watch(workoutRevisionProvider);
  return ref.watch(formAnalysisRepositoryProvider).listFor(exerciseId);
});
