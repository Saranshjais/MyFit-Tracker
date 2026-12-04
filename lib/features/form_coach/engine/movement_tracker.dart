import 'form_program.dart';
import 'pose_view.dart';

enum MovementEventType {
  /// Deepest point of the rep (bottom of a squat, top of a curl).
  peak,

  /// Back at the start position, where the next rep begins.
  rest,
}

class MovementEvent {
  const MovementEvent(this.type, this.pose, this.value);
  final MovementEventType type;

  /// The pose at the turning point.
  final PoseView pose;
  final double value;
}

/// Follows the main movement of an exercise and reports when each rep
/// turns: at its deepest point and back at the start. A turn counts once the
/// movement reverses by [Driver.reversal], or after the person pauses there.
/// Reps are not counted or shown; the turns only tell the coach when to look
/// at depth, lockout and swing.
class MovementTracker {
  MovementTracker(this.driver);
  final Driver driver;

  static const _pauseCountsAsTurn = Duration(milliseconds: 700);

  bool _towardWork = true;
  double? _extreme;
  PoseView? _extremePose;
  Duration _extremeAt = Duration.zero;

  /// The value when the pause clock ([_extremeAt]) last restarted.
  double? _clockValue;
  bool _emitted = false;

  /// Where the last turn was reported (during a pause), so carrying on further
  /// afterwards is recognised as a new turn.
  double? _emittedAt;
  double? _restLevel;
  double? _workLevel;

  double? _lastY;
  Duration? _lastTime;
  double _velocity = 0;

  /// Degrees (or units) per second of the main movement, smoothed.
  double get speed => _velocity.abs();

  /// +1 moving into the work, −1 moving back, 0 still.
  int get direction => _velocity > driver.movingSpeed ? 1 : (_velocity < -driver.movingSpeed ? -1 : 0);

  void reset() {
    _towardWork = true;
    _extreme = null;
    _extremePose = null;
    _clockValue = null;
    _emitted = false;
    _emittedAt = null;
    _restLevel = null;
    _workLevel = null;
    _lastY = null;
    _lastTime = null;
    _velocity = 0;
  }

  /// Feeds one frame. Returns the turns found in it (usually none).
  List<MovementEvent> update(PoseView pose) {
    final value = driver.signal(pose);
    if (value.isNaN) return const [];
    final t = pose.frame.time;
    // Work is always "up" in y, whichever way the angle moves.
    final y = driver.workIsLower ? -value : value;

    if (_lastY != null && _lastTime != null) {
      final dt = (t - _lastTime!).inMicroseconds / 1e6;
      if (dt > 0) _velocity = _velocity * 0.5 + ((y - _lastY!) / dt) * 0.5;
    }
    _lastY = y;
    _lastTime = t;

    if (_extreme == null) {
      _extreme = y;
      _extremePose = pose;
      _extremeAt = t;
      _clockValue = y;
      _restLevel = y;
      return const [];
    }

    final events = <MovementEvent>[];
    MovementEvent event(MovementEventType type) =>
        MovementEvent(type, _extremePose!, driver.workIsLower ? -_extreme! : _extreme!);

    if (_towardWork) {
      if (y > _extreme!) {
        _moveExtreme(y, pose, t);
      } else if (_extreme! - y >= driver.reversal) {
        if (_extreme! - _restLevel! >= driver.minRange) {
          if (!_emitted) events.add(event(MovementEventType.peak));
          _workLevel = _extreme;
          _towardWork = false;
        } else if (y < _restLevel!) {
          // Small wobble near the start position.
          _restLevel = y;
        }
        _setExtreme(y, pose, t);
        return events;
      }
      // Holding still at the deepest point also counts as the turn. Checked
      // every frame: while holding, smoothing keeps nudging the value.
      if (!_emitted && _extreme! - _restLevel! >= driver.minRange && t - _extremeAt >= _pauseCountsAsTurn) {
        events.add(event(MovementEventType.peak));
        _emitted = true;
        _emittedAt = _extreme;
      }
    } else {
      if (y < _extreme!) {
        _moveExtreme(y, pose, t);
      } else if (y - _extreme! >= driver.reversal) {
        if (_workLevel! - _extreme! >= driver.minRange) {
          if (!_emitted) events.add(event(MovementEventType.rest));
          _restLevel = _extreme;
        }
        // Not back far enough: a bounce inside the same rep.
        _towardWork = true;
        _setExtreme(y, pose, t);
        return events;
      }
      if (!_emitted && _workLevel! - _extreme! >= driver.minRange && t - _extremeAt >= _pauseCountsAsTurn) {
        events.add(event(MovementEventType.rest));
        _restLevel = _extreme;
        _emitted = true;
        _emittedAt = _extreme;
      }
    }
    return events;
  }

  /// Starts tracking a new turning point.
  void _setExtreme(double y, PoseView pose, Duration t) {
    _extreme = y;
    _extremePose = pose;
    _extremeAt = t;
    _clockValue = y;
    _emitted = false;
  }

  /// The movement went further the same way. Only a real further movement
  /// (not camera noise during a pause) makes the turn count again.
  void _moveExtreme(double y, PoseView pose, Duration t) {
    if (_emitted && (y - (_emittedAt ?? y)).abs() >= driver.reversal) _emitted = false;
    // Smoothing and camera noise creep the value along while the person holds
    // still; only real movement (counted from where the pause clock last
    // restarted, so slow steady movement counts too) restarts it.
    if ((y - _clockValue!).abs() >= driver.reversal / 4) {
      _extremeAt = t;
      _clockValue = y;
    }
    _extreme = y;
    _extremePose = pose;
  }
}
