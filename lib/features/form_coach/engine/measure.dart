import 'package:flutter/foundation.dart';

import 'form_program.dart';
import 'pose_view.dart';

/// What a measured value is counted in.
enum MeasureUnit {
  degrees,

  /// Torso lengths (shoulder centre to hip centre). Shown in centimetres once
  /// the person's height is known.
  torso,
  seconds,
  percent,
  perMinute,
}

/// The number behind a check's verdict.
@immutable
class Measure {
  const Measure(this.value, this.unit);
  final double value;
  final MeasureUnit unit;

  @override
  String toString() => 'Measure($value ${unit.name})';
}

/// The range a measured value should stay in, in the same unit.
@immutable
class CheckTarget {
  const CheckTarget({this.atLeast, this.atMost});
  final double? atLeast;
  final double? atMost;

  /// True when [value] is inside the target.
  bool accepts(double value) => (atLeast == null || value >= atLeast!) && (atMost == null || value <= atMost!);

  /// How far [value] lies outside the target, compared with the limit's size
  /// (0 when inside).
  double miss(double value) {
    if (atLeast != null && value < atLeast!) return (atLeast! - value) / (atLeast!.abs() < 1e-9 ? 1 : atLeast!.abs());
    if (atMost != null && value > atMost!) return (value - atMost!) / (atMost!.abs() < 1e-9 ? 1 : atMost!.abs());
    return 0;
  }
}

/// Measures the value a check judges. Returns null when the body points it
/// needs aren't seen, so the check counts as not checked rather than passed.
typedef MeasureFn = Measure? Function(PoseView p, Motion m);
