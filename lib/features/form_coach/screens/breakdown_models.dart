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
    this.deleteVideoWhenDone = false,
  });
  final int exerciseId;
  final String path;
  final TrackAccuracy accuracy;
  final double? heightCm;

  /// The video is the app's own copy (recorded here, or the picker's copy),
  /// to delete once the breakdown is done with it.
  final bool deleteVideoWhenDone;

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
    this.deleteVideoWhenDone = false,
  });
  final Exercise exercise;
  final SetAnalysis analysis;

  /// Null for a breakdown opened from history (numbers only).
  final String? videoPath;
  final int? savedId;
  final int? sessionExerciseId;

  /// See [BreakdownRequest.deleteVideoWhenDone].
  final bool deleteVideoWhenDone;
}

/// True for the copy the file picker makes in the app's cache (Android
/// copies a picked video there). The original in the gallery is untouched.
bool isPickerCopy(String path) => path.replaceAll('\\', '/').contains('/cache/file_picker/');

/// Deletes [path] if it exists, ignoring failures.
void deleteVideoFile(String path) {
  try {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
  } catch (_) {}
}
