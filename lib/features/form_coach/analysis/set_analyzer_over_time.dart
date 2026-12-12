part of 'set_analyzer.dart';

// -----------------------------------------------------------------------------
// Holds and cardio: checked over time, in 10-second blocks

const _blockLength = Duration(seconds: 10);

/// A last block shorter than this joins the one before it.
const _shortestBlock = Duration(seconds: 3);

/// Frame-by-frame verdicts of one check.
class _FrameVerdicts {
  _FrameVerdicts(int n) : faulted = List.filled(n, false), value = List.filled(n, null), seen = List.filled(n, false);
  final List<bool> faulted;
  final List<double?> value;
  final List<bool> seen;
  MeasureUnit? unit;
}

_FrameVerdicts _verdicts(FormCheck c, SetFrames f, int first, int last, bool Function(int i) applies) {
  final out = _FrameVerdicts(f.times.length);
  for (var i = first; i <= last; i++) {
    final p = f.poses[i];
    if (p == null || !applies(i)) continue;
    const motion = Motion(speed: 100, direction: 1);
    final m = c.measure?.call(p, motion);
    if (c.measure != null && m == null) continue;
    out.seen[i] = true;
    out.faulted[i] = c.test(p, motion) != null;
    if (m != null) {
      out.unit = m.unit;
      out.value[i] = f.scale.convert(m.value, m.unit, p);
    }
  }
  return out;
}

Duration _dt(List<Duration> times, int i) {
  final d = i + 1 < times.length ? times[i + 1] - times[i] : const Duration(milliseconds: 33);
  return d > const Duration(milliseconds: 200) ? const Duration(milliseconds: 200) : d;
}

/// Keeps only faults that last [faultTimeToFail] in a row, so a flicker of
/// the detector isn't counted.
List<bool> _lastingFaults(_FrameVerdicts v, List<Duration> times, int first, int last) {
  final out = List.filled(times.length, false);
  var i = first;
  while (i <= last) {
    if (!v.faulted[i]) {
      i++;
      continue;
    }
    var j = i, length = Duration.zero;
    while (j <= last && (v.faulted[j] || !v.seen[j])) {
      if (v.faulted[j]) length += _dt(times, j);
      j++;
    }
    if (length >= faultTimeToFail) {
      for (var k = i; k < j; k++) {
        out[k] = v.faulted[k];
      }
    }
    i = j;
  }
  return out;
}

/// `[from, to)` frame ranges of the blocks between frames [first] and [last].
List<(int, int)> _blocks(List<Duration> times, int first, int last) {
  final blocks = <(int, int)>[];
  var start = first;
  for (var i = first; i <= last; i++) {
    if (times[i] - times[start] >= _blockLength) {
      blocks.add((start, i));
      start = i;
    }
  }
  if (times[last] - times[start] < _shortestBlock && blocks.isNotEmpty) {
    final prev = blocks.removeLast();
    blocks.add((prev.$1, last + 1));
  } else {
    blocks.add((start, last + 1));
  }
  return blocks;
}

/// How a check went in frames `[from, to)` from its lasting faults.
CheckResult _overTime(
  String id,
  _FrameVerdicts v,
  List<bool> lasting,
  List<Duration> times,
  int from,
  int to,
  CheckTarget? shownTarget,
) {
  var seen = 0;
  var faultTime = Duration.zero;
  final values = <double>[], faultValues = <double>[];
  for (var i = from; i < to; i++) {
    if (!v.seen[i]) continue;
    seen++;
    final value = v.value[i];
    if (value != null) values.add(value);
    if (lasting[i]) {
      faultTime += _dt(times, i);
      if (value != null) faultValues.add(value);
    }
  }
  if (seen == 0) return CheckResult(id, CheckStatus.notChecked, reason: notSeenReason);
  final failed = faultTime >= faultTimeToFail;
  final sorted = [...values]..sort();
  return CheckResult(
    id,
    failed ? CheckStatus.failed : CheckStatus.passed,
    value: failed ? worstOf(faultValues, shownTarget) : (sorted.isEmpty ? null : sorted[sorted.length ~/ 2]),
  );
}

CheckTarget? _shownTarget(FormCheck c, MeasureUnit? unit, UnitScale scale) {
  final t = c.target;
  if (t == null || unit == null) return null;
  return CheckTarget(
    atLeast: t.atLeast == null ? null : scale.convert(t.atLeast!, unit),
    atMost: t.atMost == null ? null : scale.convert(t.atMost!, unit),
  );
}

/// First and last frames where [needs] are all seen.
(int, int)? _seenSpan(SetFrames f, Set<Joint> Function(PoseView p) needs) {
  int? first, last;
  for (var i = 0; i < f.poses.length; i++) {
    final p = f.poses[i];
    if (p == null || !needs(p).every(p.sees)) continue;
    first ??= i;
    last = i;
  }
  return first == null ? null : (first, last!);
}

const _notInPosition = Headline(
  "Couldn't see you in position. Keep your whole body in view and the phone still.",
  'आप पोज़िशन में नहीं दिखे। पूरा शरीर फ़्रेम में रखें और फ़ोन स्थिर रखें।',
);

SetAnalysis _overTimeResult(
  String exercise,
  SetFrames f,
  AnalysisProfile profile, {
  required List<RepResult> blocks,
  required List<CheckInfo> infos,
  required int score,
  required Headline headline,
  required List<int?> blockAt,
  List<Phrase> extraNotes = const [],
  double? cadence,
  Duration? holdTime,
  double? goodFormShare,
}) {
  final point = trackPoint(
    f.poses,
    f.times,
    profile.point,
    cmPerPixel: f.cmPerPixel,
    typicalTorsoPx: f.scale.typicalTorsoPx,
  );
  final line = referenceLine(f, profile);
  return SetAnalysis(
    exercise: exercise,
    kind: profile.kind,
    view: f.view,
    cmPerPixel: f.cmPerPixel,
    duration: f.duration,
    score: score,
    reps: blocks,
    checks: infos,
    headline: headline,
    notes: [...f.notes, ...extraNotes],
    phaseNames: profile.phases,
    pointLabel: profile.point.label,
    cadence: cadence,
    holdTime: holdTime,
    goodFormShare: goodFormShare,
    series: AnalysisSeries(
      times: f.times,
      poses: f.poses,
      imageSize: f.imageSize,
      pointAt: point.at,
      pointHeight: point.height,
      heightUnit: point.heightUnit,
      speed: point.speed,
      rising: point.rising,
      phaseAt: List.filled(f.times.length, null),
      repAt: blockAt,
      live: liveReadings(f, profile, point),
      referenceY: line.y,
      referenceX: line.x,
    ),
  );
}

/// Lying or leaning on the floor: the shoulder-to-ankle line within 45° of
/// level. Standing up before or after a plank doesn't count as holding it.
bool _lying(PoseView p) {
  final shoulder = p.isFront ? p.midShoulder : p[p.near.shoulder];
  final ankle = p.isFront ? p.midAnkle : p[p.near.ankle];
  final d = ankle - shoulder;
  if (d.distance == 0) return false;
  return math.atan2(d.dy.abs(), d.dx.abs()) * 180 / math.pi < 45;
}

/// Short breaks in a hold (a missed frame, a glance) up to this long are
/// bridged; a longer one ends it.
const _holdBreak = Duration(seconds: 1);

/// The longest stretch where [inPosition] holds, bridging short breaks.
(int, int)? _longestStretch(List<Duration> times, bool Function(int i) inPosition) {
  (int, int)? best;
  int? start, end;
  for (var i = 0; i < times.length; i++) {
    if (!inPosition(i)) continue;
    if (start != null && times[i] - times[end!] > _holdBreak) {
      if (best == null || times[end] - times[start] > times[best.$2] - times[best.$1]) best = (start, end);
      start = null;
    }
    start ??= i;
    end = i;
  }
  if (start != null && (best == null || times[end!] - times[start] > times[best.$2] - times[best.$1])) {
    best = (start, end!);
  }
  return best;
}

Headline _formNotCheckedOverTime(CameraView filmed, {required bool hold}) {
  final angle = filmed == CameraView.front ? 'side-on' : 'from the front';
  final angleHi = filmed == CameraView.front ? 'साइड से' : 'सामने से';
  return hold
      ? Headline(
          "Hold timed, but your form wasn't checked: film $angle for the full check.",
          'होल्ड का समय मापा गया, पर फ़ॉर्म नहीं जाँचा जा सका: पूरी जाँच के लिए $angleHi रिकॉर्ड करें।',
        )
      : Headline(
          "Cadence counted, but your form wasn't checked: film $angle for the full check.",
          'कैडेंस गिनी गई, पर फ़ॉर्म नहीं जाँचा जा सका: पूरी जाँच के लिए $angleHi रिकॉर्ड करें।',
        );
}

SetAnalysis _holdSet(String exercise, FormProgram program, AnalysisProfile profile, SetFrames f) {
  Set<Joint> needs(PoseView p) => program.requiredJoints(f.view, p.near);
  // Filmed from another angle the body line can't be judged, so any frame
  // with the body in view counts.
  final inPos = [for (final p in f.poses) p != null && needs(p).every(p.sees) && (f.wrongView || _lying(p))];
  final span = _longestStretch(f.times, (i) => inPos[i]);
  final checks = breakdownChecks(program);
  if (span == null) {
    return _overTimeResult(
      exercise,
      f,
      profile,
      blocks: const [],
      infos: const [],
      score: 0,
      headline: _notInPosition,
      blockAt: List.filled(f.times.length, null),
    );
  }
  final (first, last) = span;
  final holdTime = f.times[last] - f.times[first];
  final units = <String, MeasureUnit>{};
  final verdicts = <String, _FrameVerdicts>{};
  final lasting = <String, List<bool>>{};
  for (final c in checks) {
    if (viewReason(c, f) != null) continue;
    final v = _verdicts(c, f, first, last, (i) => inPos[i]);
    verdicts[c.id] = v;
    lasting[c.id] = _lastingFaults(v, f.times, first, last);
    if (v.unit != null) units[c.id] = v.unit!;
  }
  bool anyFault(int i) => lasting.values.any((l) => l[i]);

  /// Share of the in-position time in frames `[from, to)` with no fault.
  double share(int from, int to) {
    var good = Duration.zero, total = Duration.zero;
    for (var i = from; i < to && i <= last; i++) {
      if (!inPos[i]) continue;
      final dt = _dt(f.times, i);
      total += dt;
      if (!anyFault(i)) good += dt;
    }
    return total <= Duration.zero ? 1 : (good.inMicroseconds / total.inMicroseconds).clamp(0.0, 1.0);
  }

  final blockSpans = _blocks(f.times, first, last);
  final blockAt = List<int?>.filled(f.times.length, null);
  final blocks = <RepResult>[];
  for (var k = 0; k < blockSpans.length; k++) {
    final (from, to) = blockSpans[k];
    for (var i = from; i < to; i++) {
      blockAt[i] = k;
    }
    blocks.add(
      RepResult(
        number: k + 1,
        start: f.times[from],
        end: f.times[to - 1],
        score: (100 * share(from, to)).round(),
        checks: [
          for (final c in checks)
            viewReason(c, f) != null
                ? CheckResult(c.id, CheckStatus.notChecked, reason: viewReason(c, f))
                : _overTime(
                    c.id,
                    verdicts[c.id]!,
                    lasting[c.id]!,
                    f.times,
                    from,
                    to,
                    _shownTarget(c, units[c.id], f.scale),
                  ),
        ],
      ),
    );
  }
  final goodShare = share(first, last + 1);
  final infos = checkInfos(checks, units, f.scale);

  // The headline: the most important lasting fault and for how long.
  FormCheck? worst;
  var worstTime = Duration.zero;
  for (final c in checks) {
    final l = lasting[c.id];
    if (l == null) continue;
    var t = Duration.zero;
    for (var i = first; i <= last; i++) {
      if (l[i]) t += _dt(f.times, i);
    }
    if (t < faultTimeToFail) continue;
    if (worst == null || c.priority < worst.priority || (c.priority == worst.priority && t > worstTime)) {
      worst = c;
      worstTime = t;
    }
  }
  final held = holdTime.inMilliseconds / 1000;
  Headline headline;
  final nothingJudged = !blocks.any((b) => b.scored);
  if (worst == null && nothingJudged) {
    headline = _formNotCheckedOverTime(f.view, hold: true);
  } else if (worst == null) {
    headline = Headline(
      'Good form throughout. Held ${held.round()} s.',
      'पूरे समय अच्छा फ़ॉर्म। ${held.round()} सेकंड होल्ड किया।',
    );
  } else {
    final info = infos.firstWhere((i) => i.id == worst!.id);
    final v = verdicts[worst.id]!;
    final faultValues = [
      for (var i = first; i <= last; i++)
        if (lasting[worst.id]![i] && v.value[i] != null) v.value[i]!,
    ];
    final value = worstOf(faultValues, CheckTarget(atLeast: info.atLeast, atMost: info.atMost));
    final f1 = (worstTime.inMilliseconds / 1000).round();
    final measuredEn = info.unit == null || value == null
        ? ''
        : ' Measured ${formatValue(value, info.unit!, CoachLanguage.english)}';
    final measuredHi = info.unit == null || value == null
        ? ''
        : ' मापा गया ${formatValue(value, info.unit!, CoachLanguage.hindi)}';
    final aimEn = info.targetText(CoachLanguage.english), aimHi = info.targetText(CoachLanguage.hindi);
    final cueEn = info.cue.en.endsWith('.') ? info.cue.en : '${info.cue.en}.';
    headline = Headline(
      '$cueEn$measuredEn${aimEn == null ? '' : ', aim $aimEn'}, for $f1 s of ${held.round()} s',
      '${info.cue.hi}।$measuredHi${aimHi == null ? '' : ', लक्ष्य $aimHi'}, ${held.round()} सेकंड में से $f1 सेकंड',
    );
  }
  return _overTimeResult(
    exercise,
    f,
    profile,
    blocks: blocks,
    infos: infos,
    score: (100 * goodShare).round(),
    headline: headline,
    blockAt: blockAt,
    holdTime: holdTime,
    goodFormShare: goodShare,
  );
}

SetAnalysis _cyclicSet(String exercise, FormProgram program, AnalysisProfile profile, SetFrames f) {
  Set<Joint> needs(PoseView p) => program.requiredJoints(f.view, p.near);
  final driver = program.driver ?? profile.cycle!;
  final checks = breakdownChecks(program);
  final span = _seenSpan(f, needs);
  if (span == null) {
    return _overTimeResult(
      exercise,
      f,
      profile,
      blocks: const [],
      infos: const [],
      score: 0,
      headline: _notInPosition,
      blockAt: List.filled(f.times.length, null),
    );
  }
  final (first, last) = span;
  final values = signalOf(f, driver.signal, needs);
  final windows = profile.countPivots
      ? const <RepWindow>[]
      : segmentReps(values: values, times: f.times, workIsLower: driver.workIsLower, minRange: driver.minRange);
  final marks = profile.countPivots
      ? [
          for (final p in findPivots(
            values: values,
            times: f.times,
            workIsLower: driver.workIsLower,
            minRange: driver.minRange,
          ))
            p.index,
        ]
      : [for (final w in windows) w.work];
  final cadence = marks.length < 2
      ? null
      : (marks.length - 1) / ((f.times[marks.last] - f.times[marks.first]).inMicroseconds / 6e7);

  final units = <String, MeasureUnit>{};
  final frameChecks = [
    for (final c in checks)
      if (c.timing == CheckTiming.always || c.timing == CheckTiming.whileMoving) c,
  ];
  final verdicts = <String, _FrameVerdicts>{};
  final lasting = <String, List<bool>>{};
  for (final c in frameChecks) {
    if (viewReason(c, f) != null) continue;
    final v = _verdicts(c, f, first, last, (_) => true);
    verdicts[c.id] = v;
    lasting[c.id] = _lastingFaults(v, f.times, first, last);
    if (v.unit != null) units[c.id] = v.unit!;
  }
  // Per-cycle checks, judged on each pedal stroke or rowing stroke.
  final perCycle = <String, List<(int work, CheckResult result)>>{};
  for (final c in checks) {
    if (frameChecks.contains(c) || viewReason(c, f) != null) continue;
    for (final w in windows) {
      final out = runCheck(
        c,
        RepFrames(
          poses: f.poses,
          times: f.times,
          from: w.start,
          to: w.finish + 1,
          peak: w.work,
          rest: w.end,
          motion: repMotion(f, program.metrics, w.start, w.finish + 1),
          moving: (_) => true,
          direction: (_) => 0,
        ),
        f.scale,
      );
      if (out.unit != null) units.putIfAbsent(c.id, () => out.unit!);
      perCycle.putIfAbsent(c.id, () => []).add((w.work, out.result));
    }
  }

  final blockSpans = _blocks(f.times, first, last);
  final blockAt = List<int?>.filled(f.times.length, null);
  final blocks = <RepResult>[];
  for (var k = 0; k < blockSpans.length; k++) {
    final (from, to) = blockSpans[k];
    for (var i = from; i < to; i++) {
      blockAt[i] = k;
    }
    final results = <CheckResult>[];
    var score = 100;
    for (final c in checks) {
      final reason = viewReason(c, f);
      CheckResult r;
      if (reason != null) {
        r = CheckResult(c.id, CheckStatus.notChecked, reason: reason);
      } else if (verdicts.containsKey(c.id)) {
        r = _overTime(c.id, verdicts[c.id]!, lasting[c.id]!, f.times, from, to, _shownTarget(c, units[c.id], f.scale));
      } else {
        final inBlock = [
          for (final (work, result) in perCycle[c.id] ?? const <(int, CheckResult)>[])
            if (work >= from && work < to && result.status != CheckStatus.notChecked) result,
        ];
        if (inBlock.isEmpty) {
          r = CheckResult(c.id, CheckStatus.notChecked, reason: notSeenReason);
        } else {
          final failed = inBlock.where((x) => x.status == CheckStatus.failed).toList();
          final isFail = failed.length * 2 >= inBlock.length;
          final pool = [for (final x in isFail ? failed : inBlock) ?x.value];
          final target = _shownTarget(c, units[c.id], f.scale);
          final sorted = [...pool]..sort();
          r = CheckResult(
            c.id,
            isFail ? CheckStatus.failed : CheckStatus.passed,
            value: isFail ? worstOf(pool, target) : (sorted.isEmpty ? null : sorted[sorted.length ~/ 2]),
          );
        }
      }
      results.add(r);
      if (r.status == CheckStatus.failed) score -= penaltyFor(c.priority);
    }
    blocks.add(
      RepResult(number: k + 1, start: f.times[from], end: f.times[to - 1], score: score.clamp(0, 100), checks: results),
    );
  }
  final infos = checkInfos(checks, units, f.scale);
  final cadenceText = cadence?.round();
  final headline =
      faultHeadline(reps: blocks, checks: infos, word: 'block', hiWord: 'हिस्सा') ??
      (blocks.isNotEmpty && !blocks.any((b) => b.scored) ? _formNotCheckedOverTime(f.view, hold: false) : null) ??
      Headline(
        'Good form throughout.${cadenceText == null ? '' : ' Cadence $cadenceText/min.'}',
        'पूरे समय अच्छा फ़ॉर्म।${cadenceText == null ? '' : ' कैडेंस $cadenceText/मिनट।'}',
      );
  return _overTimeResult(
    exercise,
    f,
    profile,
    blocks: blocks,
    infos: infos,
    score: blocks.isEmpty ? 0 : (blocks.fold(0, (s, b) => s + b.score) / blocks.length).round(),
    headline: headline,
    blockAt: blockAt,
    cadence: cadence,
    extraNotes: [if (cadenceText != null) Phrase('Cadence $cadenceText/min', 'कैडेंस $cadenceText/मिनट')],
  );
}
