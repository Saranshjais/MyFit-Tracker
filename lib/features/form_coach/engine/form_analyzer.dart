import 'form_program.dart';
import 'movement_tracker.dart';
import 'phrases.dart';
import 'pose.dart';
import 'pose_view.dart';

/// A fault the analyzer currently sees.
class ActiveFault {
  ActiveFault(this.check, this.joints, this.since, {this.until});
  final FormCheck check;
  final Set<Joint> joints;
  final Duration since;

  /// For once-per-rep faults: how long they stay on screen.
  final Duration? until;
}

/// What the analyzer found in one frame.
class Assessment {
  const Assessment({
    required this.pose,
    required this.ready,
    this.setupCue,
    this.view,
    this.faults = const [],
    this.events = const [],
    this.passed = const {},
    this.repWasClean = false,
    this.time = Duration.zero,
  });

  /// Smoothed pose for drawing, or null when no person is found.
  final PoseView? pose;

  /// Setup is done and form is being checked.
  final bool ready;

  /// What to do to get set up. Null while not [ready] means the person is in
  /// place and setup is about to finish.
  final Phrase? setupCue;
  final CameraView? view;
  final List<ActiveFault> faults;
  final List<MovementEvent> events;

  /// Ids of checks that were actually run in this frame and passed. A check
  /// that was skipped (not moving, no rep turn) is not in here, so the coach
  /// never mistakes "not checked" for "fixed".
  final Set<String> passed;

  /// A rep just finished with no fault anywhere in it.
  final bool repWasClean;
  final Duration time;
}

/// Turns camera poses into form faults for one exercise: checks the person is
/// in view the right way, follows the movement, and runs the exercise's
/// checks with enough patience that camera jitter doesn't cause false alarms.
class FormAnalyzer {
  FormAnalyzer(this.program) : _tracker = program.driver == null ? null : MovementTracker(program.driver!);

  final FormProgram program;
  final MovementTracker? _tracker;

  /// A fault has to last this long before the coach mentions it.
  static const faultHold = Duration(milliseconds: 500);

  /// ...and be gone this long before it counts as fixed.
  static const clearHold = Duration(milliseconds: 300);

  /// Being in position this long completes setup.
  static const readyHold = Duration(milliseconds: 600);

  /// Losing the person for this long goes back to setup.
  static const lostHold = Duration(milliseconds: 1500);

  /// Once-per-rep faults stay on screen this long.
  static const eventFaultShown = Duration(milliseconds: 2500);

  /// A new camera view must hold this long before coaching switches to it.
  static const viewHold = Duration(milliseconds: 500);

  /// No rep turn for this long means a break: the next rep starts fresh.
  static const idleGap = Duration(seconds: 6);

  /// Frames the other side must look nearer before the near side switches.
  static const _nearSwitchFrames = 10;

  static const _smoothing = 0.5;
  static const _baselineFrames = 15;

  final Map<Joint, Landmark> _smoothed = {};
  CameraView? _view;
  CameraView? _viewCandidate;
  Duration? _viewCandidateSince;
  BodySide? _near;
  int _nearDisagree = 0;
  bool _ready = false;
  Duration? _goodSince;
  Duration? _badSince;

  final _baselineSamples = <PoseView>[];
  Baseline _baseline = Baseline();

  final Map<String, Duration> _rawSince = {};
  final Map<String, Duration> _passSince = {};
  final Map<String, ActiveFault> _active = {};
  final Map<String, ActiveFault> _eventFaults = {};
  final Map<String, ({double min, double max})> _stats = {};

  /// True when [_stats] started at the end of the previous rep, so it covers
  /// exactly one rep (not picking up the weights before the first one).
  bool _statsFromRest = false;
  Duration? _lastTurnAt;
  bool _repHadFault = false;

  bool get ready => _ready;
  CameraView? get view => _view;
  Baseline get baseline => _baseline;

  /// Feeds one frame. [frame] is null when no person was detected.
  Assessment update(PoseFrame? frame, Duration time) {
    final pose = frame == null ? null : _smooth(frame);
    final cue = pose == null ? CoachPhrases.stepIntoView : _setupProblem(pose, time);

    if (cue != null) {
      _goodSince = null;
      _badSince ??= time;
      if (!_ready || time - _badSince! >= lostHold) {
        if (_ready) _resetCoaching();
        _ready = false;
        if (pose == null) _smoothed.clear();
        return Assessment(pose: pose, ready: false, setupCue: cue, view: _view, time: time);
      }
      // A short dropout while coaching: keep going without new checks.
      return Assessment(pose: pose, ready: true, view: _view, faults: _currentFaults(time), time: time);
    }

    _badSince = null;
    if (!_ready) {
      _goodSince ??= time;
      if (time - _goodSince! < readyHold) {
        // In position: no setup cue while confirming it holds.
        return Assessment(pose: pose, ready: false, view: _view, time: time);
      }
      _ready = true;
    }

    final p = _poseFor(pose!.frame);
    _collectBaseline(p);
    return _coach(p, time);
  }

  /// A pose with this session's baseline, view and near side.
  PoseView _poseFor(PoseFrame frame) => PoseView(frame, baseline: _baseline, view: _view, nearSide: _near);

  void _resetCoaching() {
    _tracker?.reset();
    _rawSince.clear();
    _passSince.clear();
    _active.clear();
    _eventFaults.clear();
    _stats.clear();
    _statsFromRest = false;
    _lastTurnAt = null;
    _repHadFault = false;
    _baselineSamples.clear();
    _baseline = Baseline();
  }

  // ---------------------------------------------------------------------------
  // Setup

  PoseView _smooth(PoseFrame frame) {
    final out = <Joint, Landmark>{};
    for (final e in frame.landmarks.entries) {
      final prev = _smoothed[e.key];
      final l = e.value;
      out[e.key] = prev == null
          ? l
          : Landmark(
              prev.x + (l.x - prev.x) * _smoothing,
              prev.y + (l.y - prev.y) * _smoothing,
              z: prev.z + (l.z - prev.z) * _smoothing,
              likelihood: l.likelihood,
            );
    }
    _smoothed
      ..clear()
      ..addAll(out);
    return PoseView(
      PoseFrame(landmarks: out, imageSize: frame.imageSize, time: frame.time),
      baseline: _baseline,
    );
  }

  /// Null when the person is in place; otherwise what to change.
  Phrase? _setupProblem(PoseView p, Duration time) {
    const core = [Joint.leftShoulder, Joint.rightShoulder, Joint.leftHip, Joint.rightHip];
    if (core.where((j) => p.likelihood(j) >= 0.5).length < 2) return CoachPhrases.stepIntoView;

    _updateView(p, time);
    _updateNearSide(p);
    final view = _view!;
    p = PoseView(p.frame, baseline: _baseline, view: view, nearSide: _near);
    if (!program.views.contains(view)) {
      return program.viewCue ?? (program.view == CameraView.side ? CoachPhrases.turnSideways : CoachPhrases.faceCamera);
    }

    final missing = program.requiredJoints(view, p.near).where((j) => !p.sees(j)).toSet();
    if (missing.isEmpty) return null;
    bool any(Iterable<Joint> js) => js.any(missing.contains);
    if (any(const [
      Joint.leftAnkle,
      Joint.rightAnkle,
      Joint.leftHeel,
      Joint.rightHeel,
      Joint.leftToe,
      Joint.rightToe,
      Joint.leftKnee,
      Joint.rightKnee,
    ])) {
      return CoachPhrases.feetHidden;
    }
    if (any(const [Joint.leftEar, Joint.rightEar, Joint.nose])) return CoachPhrases.headHidden;
    if (any(const [Joint.leftWrist, Joint.rightWrist, Joint.leftElbow, Joint.rightElbow])) {
      // Wrists above the picture usually mean the person is too close.
      final offTop = missing.any((j) => p[j].dy < 0 || p[j].dy > p.frame.imageSize.height);
      return offTop ? CoachPhrases.wholeBody : CoachPhrases.armsHidden;
    }
    return CoachPhrases.wholeBody;
  }

  /// Shoulder width compared with torso length tells side-on from facing.
  /// Hysteresis keeps a borderline stance from flickering, and a new view must
  /// hold for [viewHold] so a quick twist doesn't wipe the coaching.
  void _updateView(PoseView p, Duration time) {
    final width = p.shoulderWidth;
    final seen = switch (_view) {
      CameraView.side => width > 0.5 ? CameraView.front : CameraView.side,
      CameraView.front => width < 0.4 ? CameraView.side : CameraView.front,
      null => width < 0.45 ? CameraView.side : CameraView.front,
    };
    if (_view == null) {
      _view = seen;
      return;
    }
    if (seen == _view) {
      _viewCandidate = null;
      return;
    }
    if (_viewCandidate != seen) {
      _viewCandidate = seen;
      _viewCandidateSince = time;
    }
    if (time - _viewCandidateSince! >= viewHold) {
      _view = seen;
      _viewCandidate = null;
      _near = null;
      if (_ready) _resetCoaching();
    }
  }

  /// Keeps the side nearer the camera steady: the other side has to look
  /// nearer for several frames in a row before it takes over.
  void _updateNearSide(PoseView p) {
    final natural = p.naturalNear.side;
    if (_near == null) {
      _near = natural;
      _nearDisagree = 0;
    } else if (natural != _near) {
      if (++_nearDisagree >= _nearSwitchFrames) {
        _near = natural;
        _nearDisagree = 0;
        if (_ready) _tracker?.reset();
      }
    } else {
      _nearDisagree = 0;
    }
  }

  void _collectBaseline(PoseView p) {
    if (_baselineSamples.length >= _baselineFrames) return;
    _baselineSamples.add(p);
    if (_baselineSamples.length < _baselineFrames) return;
    double? median(double? Function(PoseView) f) {
      final values = _baselineSamples.map(f).whereType<double>().toList()..sort();
      return values.isEmpty ? null : values[values.length ~/ 2];
    }

    final front = _view == CameraView.front;
    _baseline = Baseline(
      neck: front ? median((v) => v.neck) : null,
      footTilt: front ? null : median((v) => v.sees(v.near.heel) && v.sees(v.near.toe) ? v.footTilt : null),
      shoulderTurn: front ? null : median((v) => v.shoulderWidth),
    );
  }

  // ---------------------------------------------------------------------------
  // Checks

  Assessment _coach(PoseView p, Duration time) {
    final view = _view!;
    final checks = program.checksFor(view);
    final tracker = _tracker;
    final events = tracker?.update(p) ?? const <MovementEvent>[];
    final motion = Motion(speed: tracker?.speed ?? 0, direction: tracker?.direction ?? 0);
    final passed = <String>{};

    // A long pause (a break between sets) starts the next rep afresh.
    if (_lastTurnAt != null && time - _lastTurnAt! > idleGap) {
      _stats.clear();
      _statsFromRest = false;
      _lastTurnAt = null;
    }

    for (final m in program.metrics.entries) {
      final v = m.value(p);
      if (v.isNaN) continue;
      final s = _stats[m.key];
      _stats[m.key] = s == null ? (min: v, max: v) : (min: v < s.min ? v : s.min, max: v > s.max ? v : s.max);
    }

    // Frame-by-frame checks, with patience both ways.
    for (final c in checks) {
      if (c.timing != CheckTiming.always && c.timing != CheckTiming.whileMoving) continue;
      if (c.timing == CheckTiming.whileMoving && motion.direction == 0) continue; // Not run: not a pass.
      final joints = c.test(p, motion);
      if (joints == null) passed.add(c.id);
      if (joints != null) {
        _passSince.remove(c.id);
        final since = _rawSince.putIfAbsent(c.id, () => time);
        if (time - since >= faultHold) {
          _active[c.id] = ActiveFault(c, joints, _active[c.id]?.since ?? time);
          _repHadFault = true;
        }
      } else {
        _rawSince.remove(c.id);
        if (_active.containsKey(c.id)) {
          final since = _passSince.putIfAbsent(c.id, () => time);
          if (time - since >= clearHold) {
            _active.remove(c.id);
            _passSince.remove(c.id);
          }
        }
      }
    }

    if (_active.isNotEmpty) _repHadFault = true;

    // Once-per-rep checks at the turning points. When a program checks
    // anything at the end of the rep, praise waits until then, so a rep is
    // never praised and then corrected.
    final praiseAtRest = checks.any((c) => c.timing == CheckTiming.atRest || c.timing == CheckTiming.perRep);
    var repWasClean = false;
    for (final e in events) {
      _lastTurnAt = time;
      final peak = e.type == MovementEventType.peak;
      final atTurn = _poseFor(e.pose.frame);
      void run(FormCheck c, PoseView pose, Motion m) {
        final joints = c.test(pose, m);
        if (joints == null) {
          passed.add(c.id);
          _eventFaults.remove(c.id);
        } else {
          _repHadFault = true;
          _eventFaults[c.id] = ActiveFault(c, joints, time, until: time + eventFaultShown);
        }
      }

      for (final c in checks.where((c) => c.timing == (peak ? CheckTiming.atPeak : CheckTiming.atRest))) {
        run(c, atTurn, motion);
      }
      if (peak) {
        if (!praiseAtRest) repWasClean = !_repHadFault;
        continue;
      }
      // End of a rep. Per-rep checks only judge a window that started at the
      // previous rep's end; the first rep after a break is skipped.
      if (_statsFromRest) {
        final repMotion = Motion(speed: motion.speed, direction: motion.direction, stats: Map.of(_stats));
        for (final c in checks.where((c) => c.timing == CheckTiming.perRep)) {
          run(c, p, repMotion);
        }
      }
      if (praiseAtRest) repWasClean = !_repHadFault;
      _stats.clear();
      _statsFromRest = true;
      _repHadFault = _active.isNotEmpty;
    }

    return Assessment(
      pose: p,
      ready: true,
      view: view,
      faults: _currentFaults(time),
      events: events,
      passed: passed,
      repWasClean: repWasClean,
      time: time,
    );
  }

  List<ActiveFault> _currentFaults(Duration time) {
    _eventFaults.removeWhere((_, f) => f.until != null && time > f.until!);
    return [..._active.values, ..._eventFaults.values]..sort((a, b) {
      final byPriority = a.check.priority.compareTo(b.check.priority);
      return byPriority != 0 ? byPriority : a.since.compareTo(b.since);
    });
  }
}
