import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import 'form_program.dart';
import 'phrases.dart';
import 'pose.dart';
import 'pose_view.dart';

/// How a recorded set of an exercise is broken down.
enum AnalysisKind {
  /// Repetitions: each one scored, timed and checked.
  reps,

  /// A held position (plank): time held and time in good form.
  hold,

  /// Continuous movement (running, cycling): cadence and posture over time.
  cyclic,
}

/// The four parts of a rep, named by the driver's direction: moving
/// "towards work" means towards the deepest or highest point of the rep.
enum MovePhase {
  /// Pausing at the start position.
  restPause,

  /// Moving into the work (down in a squat, up in a curl).
  toWork,

  /// Pausing at the deepest or highest point.
  workPause,

  /// Moving back to the start.
  back,
}

/// How long the lowering (eccentric) part of a rep should take, in seconds.
@immutable
class TempoTarget {
  const TempoTarget(this.min, this.max);
  final double min;
  final double max;
}

/// The body point whose height and speed the breakdown follows (the hands
/// stand in for a dumbbell or bar).
@immutable
class TrackedPoint {
  const TrackedPoint(this.label, this.at, this.joints);
  final Phrase label;
  final Offset Function(PoseView p) at;
  final Set<Joint> Function(PoseView p) joints;
}

/// A number shown live while the breakdown plays, with the joints it is
/// measured at (numbered on the video).
@immutable
class LiveValue {
  const LiveValue(this.label, this.unit, this.value, this.joints);
  final Phrase label;
  final MeasureUnit unit;

  /// Null when it can't be measured in this frame. [start] is the first pose
  /// of the set, for values compared with the start ("Hips moved").
  final double? Function(PoseView p, PoseView start) value;
  final Set<Joint> Function(PoseView p) joints;
}

/// The dotted guide line drawn over the video.
enum ReferenceLine {
  /// Level with the hips at the start (side-on).
  hip,

  /// Vertical through the body's centre at the start (facing the phone).
  centre,
}

/// How to break down a recorded set of one exercise.
@immutable
class AnalysisProfile {
  const AnalysisProfile({
    required this.kind,
    required this.point,
    this.phases = const {},
    this.eccentric,
    this.tempo,
    this.slowerCue,
    this.live = const [],
    this.cycle,
    this.countPivots = false,
    this.line,
    this.allowsTravel = false,
  });

  final AnalysisKind kind;

  /// Name of each part of a rep ("Stretch", "Pull", "Squeeze", "Lower").
  final Map<MovePhase, Phrase> phases;

  /// The moving phase that lowers the weight or body against gravity, whose
  /// time [tempo] judges. Null for ballistic moves.
  final MovePhase? eccentric;
  final TempoTarget? tempo;

  /// Start of the tempo fix ("Lower slower").
  final Phrase? slowerCue;
  final TrackedPoint point;

  /// Values shown live, the main movement first.
  final List<LiveValue> live;

  /// The repeating movement for cyclic programs that have no driver.
  final Driver? cycle;

  /// Each turn of [cycle] is one step (running), rather than each full cycle.
  final bool countPivots;

  /// Null picks by camera view: hip line side-on, centre line from the front.
  final ReferenceLine? line;

  /// Reps may carry the whole body across the picture (burpees). Otherwise
  /// such movement is walking, not reps.
  final bool allowsTravel;
}
