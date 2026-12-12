import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../exercises/exercise.dart';
import '../analysis/set_analysis.dart';
import '../device/video_pose_tracker.dart';

/// A video to analyse, from the setup sheet.
@immutable
class BreakdownRequest {
  const BreakdownRequest({
    required this.exerciseId,
    required this.path,
    required this.accuracy,
    this.heightCm,
    this.sessionExerciseId,
  });
  final int exerciseId;
  final String path;
  final TrackAccuracy accuracy;
  final double? heightCm;

  /// Set when started from a live workout, so the reps can be logged.
  final int? sessionExerciseId;
}

/// A finished breakdown to show.
@immutable
class BreakdownView {
  const BreakdownView({
    required this.exercise,
    required this.analysis,
    this.videoPath,
    this.savedId,
    this.sessionExerciseId,
  });
  final Exercise exercise;
  final SetAnalysis analysis;

  /// Null for a breakdown opened from history (numbers only).
  final String? videoPath;
  final int? savedId;
  final int? sessionExerciseId;
}

/// True for a video kept in the app's own cache (recorded here, or the copy
/// the file picker makes), which can be deleted when the breakdown closes.
/// Videos elsewhere (the gallery) are never touched.
bool isAppCacheVideo(String path) {
  try {
    final cache = Directory.systemTemp.resolveSymbolicLinksSync();
    final file = File(path).absolute.path;
    return file.startsWith(cache) || file.startsWith(Directory.systemTemp.path);
  } catch (_) {
    return false;
  }
}
