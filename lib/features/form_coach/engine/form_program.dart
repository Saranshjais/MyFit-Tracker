import 'package:flutter/foundation.dart';

import 'analysis_profile.dart';
import 'measure.dart';
import 'phrases.dart';
import 'pose.dart';
import 'pose_view.dart';

export 'measure.dart';

/// When a check runs.
enum CheckTiming {
  /// Every frame. The fault must last a moment before the coach reacts.
  always,

  /// Every frame while the body is moving (not during pauses).
  whileMoving,

  /// Once per rep, on the pose at the deepest or highest point of the
  /// movement (e.g. squat depth).
  atPeak,

  /// Once per rep, on the pose where the movement turns back at the start
  /// position (e.g. arms straight at the top of a push-up).
  atRest,

  /// Once per rep, when it ends, using the range of [FormProgram.metrics]
  /// seen during the rep (e.g. how much the torso swung).
  perRep,
}

/// Importance of a fault. The coach always talks about the most important
/// one first.
abstract final class Priority {
  /// Could hurt: dropping hips under load, arching the back, locking knees.
  static const safety = 1;

  /// Main technique: elbows drifting, knees caving, swinging.
  static const technique = 2;

  /// Range of motion: not deep enough, not straightening.
  static const range = 3;

  /// Polish: head position, tempo.
  static const detail = 4;
}

/// What the movement is doing right now, for checks that need it.
class Motion {
  const Motion({this.speed = 0, this.direction = 0, this.stats = const {}});

  /// Speed of the main movement in degrees (or units) per second.
  final double speed;

  /// +1 moving into the work (down in a squat), −1 moving back, 0 still.
  final int direction;

  /// For [CheckTiming.perRep]: the lowest and highest value of each metric
  /// during the rep that just ended.
  final Map<String, ({double min, double max})> stats;

  double range(String metric) {
    final s = stats[metric];
    return s == null ? 0 : s.max - s.min;
  }

  static const none = Motion();
}

/// Returns the joints at fault, or null when this check passes.
typedef FaultTest = Set<Joint>? Function(PoseView p, Motion m);

/// One thing to get right, with the fix the coach gives when it's wrong.
@immutable
class FormCheck {
  const FormCheck({
    required this.id,
    required this.cue,
    required this.test,
    this.timing = CheckTiming.always,
    this.priority = Priority.technique,
    this.views,
    this.label,
    this.measure,
    this.target,
    this.isTempo = false,
  });

  final String id;

  /// What to do to fix it.
  final Phrase cue;
  final FaultTest test;
  final CheckTiming timing;
  final int priority;

  /// Camera views this check works in. Null = every view of the program.
  final Set<CameraView>? views;

  /// Short name of what good looks like ("Full stretch at the bottom"),
  /// shown in set breakdowns. The live coach doesn't use it.
  final Phrase? label;

  /// The value the verdict is based on, for set breakdowns.
  final MeasureFn? measure;

  /// Where [measure] should be, in its unit.
  final CheckTarget? target;

  /// A speed check for the live coach. Set breakdowns judge tempo from the
  /// time each phase takes instead, so they skip these.
  final bool isTempo;

  bool runsIn(CameraView view) => views == null || views!.contains(view);
}

/// The main movement of an exercise as one number per frame (usually a joint
/// angle), so the coach knows where each rep starts, turns and ends.
@immutable
class Driver {
  const Driver(this.signal, {required this.workIsLower, this.minRange = 30, this.reversal = 8, this.movingSpeed = 15});

  final double Function(PoseView p) signal;

  /// True when doing the rep makes the number smaller (e.g. the knee angle
  /// drops as you squat down).
  final bool workIsLower;

  /// Smallest movement that counts as a rep, so fidgeting is ignored.
  final double minRange;

  /// How far the number has to come back before a turn is recognised.
  final double reversal;

  /// Speed (units per second) above which the body counts as moving, for
  /// [CheckTiming.whileMoving] checks. Small movements need a lower value.
  final double movingSpeed;
}

/// Everything the coach needs to watch one exercise.
@immutable
class FormProgram {
  const FormProgram({
    required this.exercise,
    required this.view,
    required this.needs,
    required this.setup,
    required this.checks,
    this.otherViews = const {},
    this.driver,
    this.metrics = const {},
    this.goodRep,
    this.limited,
    this.isHold = false,
    this.viewCue,
    this.analysis,
  });

  /// How a recorded set is broken down (set breakdowns only).
  final AnalysisProfile? analysis;

  /// Name of the bundled exercise this program belongs to.
  final String exercise;

  /// The view the coach asks for.
  final CameraView view;

  /// Other views that also work, with the checks marked for them.
  final Set<CameraView> otherViews;

  /// Body points that must be visible (near side when side-on, both sides
  /// when facing the phone).
  final Set<JointRole> needs;

  /// Where to put the phone.
  final Phrase setup;

  /// Said when the person stands in a view this exercise can't use. Defaults
  /// to "turn sideways" / "face the phone".
  final Phrase? viewCue;

  final List<FormCheck> checks;
  final Driver? driver;

  /// Values tracked through each rep for [CheckTiming.perRep] checks.
  final Map<String, double Function(PoseView p)> metrics;

  /// Said now and then after a rep with no faults.
  final Phrase? goodRep;

  /// Why some things can't be checked for this exercise, shown to the user.
  final Phrase? limited;

  /// Held position (plank) rather than reps.
  final bool isHold;

  Set<CameraView> get views => {view, ...otherViews};

  List<FormCheck> checksFor(CameraView v) => [
    for (final c in checks)
      if (c.runsIn(v)) c,
  ];

  /// Joints that must be seen in [v], given the near side for side-on views.
  Set<Joint> requiredJoints(CameraView v, SideJoints near) => {
    for (final r in needs)
      if (v == CameraView.side) near.role(r) else ...[SideJoints.left.role(r), SideJoints.right.role(r)],
  };
}
