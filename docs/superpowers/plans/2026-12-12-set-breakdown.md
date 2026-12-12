# Set Breakdown Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Analyse a recorded set (in-app recording or gallery video) for any exercise. Play it back under a reel-style dashboard: rep scores, phases, cm/m·s⁻¹ measurements, per-rep checks with measured values, and one specific fix.

**Architecture:**
- **Native frame decoding:** Kotlin MediaCodec / Swift AVAssetReader, behind a method channel.
- **Pose detection in Dart:** ML Kit runs on each frame and produces a `PoseTrack`.
- **Pure-Dart offline analyser:** `PoseTrack` + `FormProgram` → `SetAnalysis`.
- **Breakdown screen:** syncs the overlay and dashboard to `video_player`.

The live coach engine is extended with *optional* fields only, so live behaviour is unchanged.

**Tech Stack:**
- Flutter 3.47 / Dart 3.13, Riverpod 3, sqflite, go_router
- google_mlkit_pose_detection, camera, video_player, file_picker, flutter_tts
- Kotlin (Android), Swift (iOS)

**Spec:** `docs/superpowers/specs/2026-12-12-set-breakdown-design.md`

## Global Constraints

- All analysis on the phone; no new permissions except what camera recording already has; no internet.
- No new pub dependencies (everything needed is already in `pubspec.yaml`).
- Live form coach behaviour unchanged: all 216 existing tests must keep passing at every commit.
- Every user-facing coaching string is a `Phrase(en, hi)`; UI chrome (buttons, titles) is English like the rest of the app.
- A check that could not be measured is `CheckStatus.notChecked`, never `passed`.
- Score penalties: safety 25, technique 15, range 12, detail 6; tempo up to 10, scaled = `round(10 × clamp((min − actual) / min, 0, 1))`; rep score clamped 0–100; set score = rounded mean of rep (or block) scores.
- Frame faults fail a rep when they last ≥ 0.5 s in total (or ≥ 40% of the rep when the rep is shorter than 1.25 s).
- Pauses = time within 10% of the rep's range of a turning point.
- Calibration ratios (share of stature): thigh 0.245, shank 0.246, upper arm 0.186, forearm 0.146, torso (shoulder→hip) 0.288. Accept height 100–250 cm.
- Accuracy: Best = every frame, `PoseDetectionModel.accurate`; Faster = every 2nd frame, `PoseDetectionModel.base`. Both `PoseDetectionMode.stream`.
- Frames longer than 1280 px on the long side are downscaled by an integer factor on the native side.
- Save video is Android-only (screen recording); hide the button elsewhere.
- Run tests with `flutter test`; static checks with `flutter analyze` (must stay clean).

## Review Focus

1. **Rotated/mirrored video** (portrait phone video with rotation metadata 90/270, front-camera recordings): poses must be upright and the overlay must sit on the body. Test in Task 9 (`tracker swaps size for rotated video`).
2. **Person walking in/out or racking the weight** (null frames, partial bodies): no phantom reps, unseen checks are notChecked. Tests in Task 5 (`gaps longer than 0.3 s split the signal`) and Task 6 (`unseen joints are not checked, not passed`).
3. **No height in profile / implausible height**: no cm or m/s; values fall back to % of torso; the screen says how to get cm. Test in Task 6 (`without height values are torso percent and speed is null`).
4. **Long or high-frame-rate videos** (3 min, 60 fps, variable frame rate): memory stays bounded (batch pull), timestamps come from frames, cancel works. Tests in Task 9 (`tracker pulls in batches and can be cancelled`) and Task 5 (`irregular timestamps give phase times in seconds`).
5. **Wrong camera angle filmed** (front view for a side-only program): a note explains it, and side-only checks are notChecked. Test in Task 6 (`wrong view gives a note and notChecked`).

---

## File Structure

Engine (camera-free, unit-tested):
- `lib/features/form_coach/engine/measure.dart`: **new**. `MeasureUnit`, `Measure`, `CheckTarget`, `MeasureFn`.
- `lib/features/form_coach/engine/analysis_profile.dart`: **new**. `AnalysisKind`, `MovePhase`, `TempoTarget`, `TrackedPoint`, `LiveValue`, `AnalysisProfile`.
- `lib/features/form_coach/engine/form_program.dart`: **modify**. `FormCheck` gets `label/measure/target/isTempo`; `FormProgram` gets `analysis`.
- `lib/features/form_coach/programs/common_checks.dart`: **modify**. The helpers fill in labels/measures/targets.
- `lib/features/form_coach/programs/analysis_presets.dart`: **new**. Preset profiles and tracked points.
- `lib/features/form_coach/programs/{chest_back,legs,shoulders_arms,core_cardio}.dart`: **modify**. Labels, measures and profiles.

Offline analysis (`lib/features/form_coach/analysis/`):
- `pose_track.dart`: `PoseTrack`, `TrackFrame`, `smoothTrack`, `decideView`.
- `calibration.dart`: `Calibration.fromTrack`.
- `rep_segmenter.dart`: `findPivots`, `segmentReps`, `RepWindow`.
- `set_analysis.dart`: the result model, `DisplayUnit`, `formatValue`, JSON.
- `check_runner.dart`: evaluates `FormCheck`s over a frame window.
- `kinematics.dart`: tracked-point height/speed series.
- `headline.dart`: builds the headline fix text.
- `set_analyzer.dart`: `analyzeSet(...)`, dispatching to reps / hold / cyclic / custom.
- `custom_profile.dart`: automatic driver for custom exercises.
- `form_analysis_repository.dart`: DB access and providers.

Device:
- `lib/features/form_coach/device/video_frames.dart`: `VideoFrameSource` + the channel implementation.
- `lib/features/form_coach/device/video_pose_tracker.dart`: `VideoPoseTracker`, `PoseFrameDetector`.
- `android/app/src/main/kotlin/com/saranshjais/myfittracker/VideoFrameReader.kt` (new) + `MainActivity.kt` (register the channel).
- `ios/Runner/AppDelegate.swift`: register a `VideoFrameReader` class (same file, so no Xcode project edits).

Screens (`lib/features/form_coach/screens/`):
- `analyse_setup_sheet.dart`, `record_set_screen.dart`, `analysing_screen.dart`, `breakdown_screen.dart`, `breakdown_report_screen.dart`.
- `breakdown/`: `breakdown_playback.dart`, `overlay_painter.dart`, `height_graph.dart`, `dashboard.dart`.
- Modify: `core/routing/app_router.dart`, `exercises/exercise_detail_screen.dart`, `workout/screens/session_screen.dart`, `workout/session_controller.dart`, `core/database/app_database.dart`, `README.md`.

Tests:
- `test/unit/breakdown/` (one file per analysis unit)
- `test/helpers/set_tracks.dart` (synthetic tracks)
- `test/widget/breakdown_screen_test.dart`, `test/widget/analyse_flow_test.dart`
- `test/database/form_analysis_repository_test.dart`

---

### Task 1: Measured, labelled checks in the engine

**Files:**
- Create: `lib/features/form_coach/engine/measure.dart`
- Modify: `lib/features/form_coach/engine/form_program.dart`, `lib/features/form_coach/programs/common_checks.dart`
- Test: `test/unit/breakdown/measure_test.dart`

**Interfaces:**
- Produces:
  - `enum MeasureUnit { degrees, torso, seconds, percent, perMinute }`. `torso` = torso lengths.
  - `class Measure { const Measure(this.value, this.unit); final double value; final MeasureUnit unit; }`
  - `class CheckTarget { const CheckTarget({this.atLeast, this.atMost}); final double? atLeast, atMost; }`
  - `typedef MeasureFn = Measure? Function(PoseView p, Motion m);`. It returns null when the joints it needs aren't seen (`p.sees`).
- `FormCheck` gains optional named fields `Phrase? label`, `MeasureFn? measure`, `CheckTarget? target`, `bool isTempo = false`.
- `rangeCheck(...)` gains:
  - required `Phrase label`
  - `MeasureUnit unit = MeasureUnit.degrees`, and `double unitScale = 1`; the measure is `value(p) × unitScale`
  - its target is derived from `atLeast`/`atMost` × `unitScale`
- Every helper in `common_checks.dart` gains an optional `Phrase? label` parameter, defaulting to the label below, and supplies its measure and target:

| helper | default label (en) | measure | target |
|---|---|---|---|
| hipSag | Hips in line | `belowLine(hip,shoulder,ankle)` torso | atMost limit |
| hipPike | Hips not piked | `−belowLine(...)` torso | atMost limit |
| headInLine | Head in line | angle ear-shoulder-hip ° (null if ear unseen) | atLeast minAngle |
| backFlat | Back flat | same angle ° | atLeast minAngle |
| leanForward | Chest up | torsoLean ° | atMost maxLean |
| leanBack | Not leaning back | −torsoLean ° | atMost maxLean |
| noSwing | Torso still | `m.range('lean')` ° | atMost maxRange |
| elbowsPinned | Elbows by your sides | fromDown(shoulder,elbow) ° | atMost maxAngle |
| tempo | Controlled speed | `m.speed` (unit degrees, i.e. °/s) | atMost maxSpeed; `isTempo: true` |
| noShrug | Shoulders down | neck / baseline × 100 % | atLeast keep×100 |
| evenArms | Arms even | \|above(lWrist,rWrist)\| torso | atMost maxGap |
| wristsOverElbows | Wrists over elbows | worst side fromUp(elbow,wrist) ° | atMost maxTilt |
| heelsDown | Heels down | footTilt − baseline ° | atMost maxLift |
| kneesOut | Knees over toes | worst-side inward torso | atMost maxInward |
| evenWeight | Weight even | hip shift torso | atMost maxShift |

- [ ] **Step 1: Write failing tests** in `measure_test.dart`. They use `PoseView(PoseFrame(landmarks: …, imageSize: poseImageSize, time: Duration.zero), view: …)` from `test/helpers/pose_bodies.dart`:
  - `hipSag measures the hip drop in torso lengths`: `plankBody(hipDrop: 60)` → `measure!.unit == MeasureUnit.torso`; value `closeTo(p.belowLine(...), 1e-9)` and `> 0.15`; `target!.atMost == 0.15`.
  - `rangeCheck carries its value and target`: `rangeCheck(id:'t', label: Phrase('a','b'), cue: …, timing: atPeak, value: (p)=>p.elbowAngle(), atMost: 75, joints: …)` on `sideBody(upperArm: 0, forearm: 120)` → value `closeTo(p.elbowAngle(), 1e-9)`, `target.atMost == 75`, unit degrees.
  - `unitScale converts the measure`: rangeCheck with `unit: MeasureUnit.torso, unitScale: 0.01, atLeast: 35` → `target.atLeast == 0.35`.
  - `headInLine is unmeasured when the ear is unseen`: ear likelihood 0 → `measure` returns null.
  - `tempo checks are flagged`: `tempo(maxSpeed: 300, direction: -1, joints: (_) => {})`.isTempo == true.
  - `helpers have default labels`: `leanBack().label!.en == 'Not leaning back'`; `label!.hi` is non-empty.
- [ ] **Step 2: Run** `flutter test test/unit/breakdown/measure_test.dart`. Expected: FAIL (`measure.dart` missing).
- [ ] **Step 3: Implement** `measure.dart`, the `FormCheck` fields and the helper measures/labels per the table. Write a Hindi label for each default. `rangeCheck` now requires `label`. Add a temporary `label: const Phrase('', '')` at each existing `rangeCheck` call so the programs compile; Task 2 replaces every one of them.
- [ ] **Step 4: Run** `flutter test`. Expected: all pass (216 existing + new).
- [ ] **Step 5: Commit** `git commit -m "Give form checks labels, measured values and targets"`.

### Task 2: Labels and measures for every check in every program

**Files:**
- Modify: `lib/features/form_coach/programs/chest_back.dart`, `legs.dart`, `shoulders_arms.dart`, `core_cardio.dart`
- Test: `test/unit/breakdown/program_checks_test.dart`

**Interfaces:**
- Consumes: Task 1 fields.
- Produces: every `FormCheck` in `allFormPrograms` has:
  - a positive `label` naming what good looks like, e.g. "Full stretch at the bottom", "Dumbbell to the hip", "Chin over the bar"
  - a `measure` and a `target` consistent with its `test`: the target's limit is the same threshold the test uses, and the unit is the one the value is in. Torso-relative distances use `MeasureUnit.torso`.

- [ ] **Step 1: Write failing tests:**
  - `every check has a two-language label`: for each program and check, `label != null`, both strings non-empty, and `label.en != cue.en`.
  - `every check has a measure and target`: `measure != null && target != null`, except ids in `const unmeasured = {'legs_first'}` (Rowing Machine; a sequence fault with no single number).
  - `check ids are unique within a program`.
  - `targets agree with tests on sample bodies`: for Barbell Curl `top`, Squat depth check, Plank `hip_sag` and Pull-up `full_hang`, build one passing and one failing body. Then `test(p, m) == null` ⇔ the measure is within the target.
- [ ] **Step 2: Run** `flutter test test/unit/breakdown/program_checks_test.dart`. Expected: FAIL (labels missing).
- [ ] **Step 3: Implement.** Write a label, measure and target for each of the ~49 hand-written `FormCheck`s and ~57 `rangeCheck`s; for `rangeCheck`s whose value is "100 × torso" (e.g. `_twist`, `squatDepth`), pass `unit: MeasureUnit.torso, unitScale: 0.01`. Use `eachSide` checks' worst side as the measure. Hindi in the same register as the existing cues.
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: Commit** `git commit -m "Label and measure every form check"`.

### Task 3: Analysis profiles for every exercise

**Files:**
- Create: `lib/features/form_coach/engine/analysis_profile.dart`, `lib/features/form_coach/programs/analysis_presets.dart`
- Modify: `engine/form_program.dart` (field `final AnalysisProfile? analysis;`), the four program files
- Test: `test/unit/breakdown/analysis_profiles_test.dart`

**Interfaces:**
- Produces:
  - `enum AnalysisKind { reps, hold, cyclic }`
  - `enum MovePhase { restPause, toWork, workPause, back }`. `toWork` = moving towards the driver's work extreme.
  - `class TempoTarget { const TempoTarget(this.min, this.max); final double min, max; }`, in seconds.
  - `class TrackedPoint { const TrackedPoint(this.label, this.at, this.joints); final Phrase label; final Offset Function(PoseView p) at; final Set<Joint> Function(PoseView p) joints; }`
  - `class LiveValue { const LiveValue(this.label, this.unit, this.value, this.joints); final Phrase label; final MeasureUnit unit; final double? Function(PoseView p, PoseView start) value; final Set<Joint> Function(PoseView p) joints; }`. `start` = the first pose of the set (for "Torso vs start", "Hips moved").
  - `class AnalysisProfile`. Const constructor with fields:
    - `kind`
    - `Map<MovePhase, Phrase> phases`
    - `MovePhase? eccentric`
    - `TempoTarget? tempo`
    - `Phrase? slowerCue` (e.g. "Lower slower")
    - `TrackedPoint point`
    - `List<LiveValue> live`
    - `Driver? cycle` (for cyclic programs without a driver)
    - `bool countPivots = false` (each turn is one step)
    - `ReferenceLine? line` (enum `{ hip, centre }`)
  - `FormProgram.analysis` (nullable only so old test fixtures still construct).
  - `analysis_presets.dart` exposes:
    - `TrackedPoints.wrist/shoulder/hip/knee/ankle/heel`: near side when side-on, the midpoint of both sides when front-on; `TrackedPoints.workingWrist` uses `workingArm`.
    - The preset builders `pullPreset`, `curlPreset`, `raisePreset`, `pressPreset`, `pressDownPreset`, `squatPreset`, `hingePreset`, `ballisticPreset`, `crunchPreset`, `holdPreset`, `cyclicPreset`. Each takes `{required TrackedPoint point, required LiveValue main, Phrase? slowerCue, TempoTarget? tempo}` with defaults. The phase names below are the presets' defaults.

Per-exercise mapping (what Step 3 writes; `main` = first live value):

| Exercises | preset | phases (restPause / toWork / workPause / back) | eccentric | tempo | point | main |
|---|---|---|---|---|---|---|
| Barbell Row, One-Arm Dumbbell Row (point workingWrist), Seated Cable Row, Lat Pulldown, Face Pull, Pull-up (point shoulder) | pull | Stretch / Pull / Squeeze / Lower | back | 1.5–3 | wrist | Elbow ° |
| Biceps, Barbell, Hammer, Preacher Curl; Lying Leg Curl (point ankle, main Knee) | curl | Bottom / Lift / Squeeze / Lower | back | 1.5–3 | wrist | Elbow ° |
| Lateral, Front Raise, Rear Delt Fly (main Shoulder = armRaise); Dumbbell Shrug (point shoulder, main Shoulder lift torso); Standing Calf Raise (point heel, main Heel lift °); Leg Extension (point ankle, main Knee); Hip Thrust (point hip, main Hip); Triceps Pushdown / Overhead Triceps Extension (main Elbow) | raise | Start / Raise / Hold / Lower | back | 1.5–3 | wrist | per row |
| Shoulder Press, Overhead Press | press | Rack / Press / Lockout / Lower | back | 1.5–3 | wrist | Elbow ° |
| Bench Press, Incline DB Press, Decline Bench, DB Bench Press, Close-Grip Bench (point wrist); Push-up, Bench Dips (point shoulder); Skull Crusher (point wrist); Chest Fly (main Hands apart torso) | pressDown | Lockout / Lower / Bottom / Press | toWork | 1.5–3 | per row | Elbow ° |
| Cable Crossover, Pec Deck | raise with phases Open / Bring together / Squeeze / Return | | back | 1.5–3 | wrist | Hands apart torso |
| Squat, Goblet Squat, Walking Lunge, Bulgarian Split Squat (point hip); Leg Press (point ankle) | squat | Top / Down / Bottom / Up | toWork | 1.5–3 | hip | Knee ° |
| Deadlift (tempo 1–3), Romanian Deadlift | hinge | Lockout / Hinge down / Bottom / Stand up | toWork | 1.5–3 | wrist | Hip ° |
| Kettlebell Swing (point wrist, main Hip), Burpee (point hip, main Body angle) | ballistic | Top / Swing back / Bottom / Drive | null | null | | |
| Crunch, Cable Crunch (main Torso lift °, tempo 1–3), Hanging Leg Raise (point knee, main Hip), Russian Twist (phases One side / Twist / Other side / Twist back, eccentric null, tempo null, main Hands to side torso) | crunch | Start / Crunch / Hold / Return | back | 1–3 | shoulder | |
| Plank, Side Plank | hold (kind hold) | n/a | | | hip | Hip line torso |
| Treadmill Run, Brisk Walk (cycle `100 × ahead(leftAnkle,rightAnkle)`, minRange 30, reversal 10, countPivots), Jump Rope (cycle `−100 × midHip.dy / torsoLength`, minRange 6, reversal 3), Cycling, Rowing Machine (program driver) | cyclic | | | | ankle / hip / knee / hip | Stride / Jump / Knee / Knee |

Live values for every reps preset, after `main`:
- **Torso vs start:** side view only; torsoLean − start.torsoLean, °.
- **Hips moved:** distance of the near hip from start, torso.
- **{point label} height:** tracked point above the lowest point. Filled in by the analyser, not by a `LiveValue`.

- [ ] **Step 1: Write failing tests:**
  - `every program has a profile`: `program.analysis != null` for all 53.
  - `kinds`: Plank, Side Plank → `hold`; Treadmill Run, Brisk Walk, Jump Rope, Cycling, Rowing Machine → `cyclic`; all others → `reps`.
  - `reps and cyclic programs can be segmented`: `driver != null || analysis.cycle != null`.
  - `phase names complete`: reps programs have all 4 `MovePhase` keys with non-empty en/hi.
  - `tempo only with an eccentric`: `tempo != null` ⇒ `eccentric != null`; Kettlebell Swing, Burpee and Russian Twist have `tempo == null`.
  - `eccentric direction`: Skull Crusher, Squat, Bench Press → `toWork`; Barbell Curl, Barbell Row, Triceps Pushdown → `back`.
  - `tracked point is a seen joint`: on `sideBody()` (side programs) or `frontBody()` (front programs), `point.joints(p)` are all seen.
- [ ] **Step 2: Run** `flutter test test/unit/breakdown/analysis_profiles_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the profile types, the presets and `analysis:` on every program per the table.
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: Commit** `git commit -m "Add set-breakdown profiles for every exercise"`.

### Task 4: Pose track, smoothing, view and calibration

**Files:**
- Create: `lib/features/form_coach/analysis/pose_track.dart`, `analysis/calibration.dart`, `test/helpers/set_tracks.dart`
- Test: `test/unit/breakdown/pose_track_test.dart`

**Interfaces:**
- Produces:
  - `class TrackFrame { const TrackFrame(this.time, this.pose); final Duration time; final PoseFrame? pose; }`
  - `class PoseTrack { const PoseTrack({required this.frames, required this.imageSize}); final List<TrackFrame> frames; final Size imageSize; Duration get duration; }`
  - `PoseTrack smoothTrack(PoseTrack raw)`: per joint, over frames where likelihood ≥ 0.5, a centred median of 5 and then a centred mean of 5. Unseen joints are kept as they are.
  - `({CameraView view, BodySide near})? decideView(PoseTrack t)`: majority over frames where ≥ 2 core joints are seen. Side when `shoulderWidth < 0.45`; near side by `naturalNear` majority. Null if no frame qualifies.
  - `class Calibration { const Calibration(this.cmPerPixel); final double cmPerPixel; static Calibration? fromTrack(PoseTrack t, double? heightCm, BodySide near); double cm(double px); }`. For each segment, take the 95th percentile of its pixel length over frames where both ends are seen, and divide by its ratio. stature px = median of the per-segment estimates. Null if fewer than 2 segments, or the height is null or outside 100–250.
  - `set_tracks.dart` helpers:
    - `PoseTrack trackOf(List<Map<Joint, Landmark>?> bodies, {Duration gap = poseFrameGap})`
    - `PoseTrack curlTrack({required List<CurlRep> reps, double restS = 0.6, double torso = 5})`
    - `class CurlRep { const CurlRep({this.liftS = 1, this.squeezeS = 0.3, this.lowerS = 2, this.topForearm = 140, this.torsoAtTop = 5}); }`. Forearm angle eases (cosine) 0 → topForearm → 0, built on `sideBody(forearm: …, torso: …)`.
- [ ] **Step 1: Write failing tests:**
  - `smoothing removes a one-frame spike`: 15 identical sideBody frames, frame 7 wrist +200 px → smoothed frame 7 wrist within 5 px of the others.
  - `smoothing does not lag a steady ramp`: wrist x rising 10 px/frame → smoothed middle frames within 1 px of raw.
  - `decideView`: sideBody frames → side/left; `sideBody(nearSide: BodySide.right)` → right; frontBody → front.
  - `calibration from body segments`: sideBody frames, height 175 → `cmPerPixel closeTo(175 / 868.0, 0.002)`. Segment px: thigh 220, shank 200, torso 250, upper arm 150, forearm 140.
  - `calibration needs a plausible height and two segments`: null for heightCm null, 80 and 300; null when only shoulders and hips are seen.
- [ ] **Step 2: Run** `flutter test test/unit/breakdown/pose_track_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the two files and the helper.
- [ ] **Step 4: Run** it again. Expected: PASS.
- [ ] **Step 5: Commit** `git commit -m "Add pose track smoothing, view decision and height calibration"`.

### Task 5: Rep segmentation and phases

**Files:**
- Create: `lib/features/form_coach/analysis/rep_segmenter.dart`
- Test: `test/unit/breakdown/rep_segmenter_test.dart`

**Interfaces:**
- Produces:
  - `class Pivot { const Pivot(this.index, this.isWork); final int index; final bool isWork; }`
  - `List<Pivot> findPivots({required List<double?> values, required List<Duration> times, required bool workIsLower, required double minRange})`. Work orientation `y = workIsLower ? −v : v`, so work pivots are maxima of y. Rules:
    - **Gaps:** linearly interpolate null gaps ≤ 0.3 s. Longer gaps split the signal into separate runs, with no pivot across a gap.
    - **Turns:** zig-zag with threshold `minRange`. An extreme is confirmed once y moves back by ≥ minRange.
    - **Start:** the first sample of each run is a pivot of the type opposite to its first confirmed move.
    - **End:** the final extreme of a run is a pivot if it is ≥ minRange from the last pivot.
  - `class RepWindow { final int start, work, end; final double range; final Map<MovePhase, (int, int)> phases; }`. Phase index ranges are inclusive-exclusive.
  - `List<RepWindow> segmentReps({…same params…})`:
    - **Rep:** a rest pivot → work pivot → rest pivot.
    - **Leading half rep:** a work pivot at index 0 of a run, followed by a rest, is a rep starting at that pivot (a deadlift from the floor).
    - **Trailing:** a work pivot with no rest after it is dropped.
    - **range** = y(work) − min(y(start), y(end)).
    - **Phases:**
      - restPause runs from start while |y − y(start)| ≤ 0.1·range.
      - toWork runs until y is within 0.1·range of y(work).
      - workPause holds while y stays within 0.1·range of y(work).
      - back runs until y is within 0.1·range of y(end) (or until end).
- [ ] **Step 1: Write failing tests**, with values built in the test (e.g. cosine reps at 30 fps):
  - `three reps found`: 3 cycles, 0→90→0 → 3 reps; `work` indices at the peaks ±1.
  - `fidgeting is not a rep`: amplitude 20 with minRange 30 → 0 reps.
  - `starting at the work end counts the first rep`: signal begins at the peak.
  - `an unfinished last rep is dropped`: 2 full reps + one descent → 2.
  - `gaps longer than 0.3 s split the signal`: 0.5 s of nulls mid-way through rep 2, then a full rep 3 → reps 1 and 3 only.
  - `phase durations`: a rep with lift 1.0 s, top hold 0.5 s, lower 2.0 s → `toWork` ≈ 0.9–1.1 s, `workPause` ≈ 0.4–0.7 s, `back` ≈ 1.8–2.1 s (durations come from `times`).
  - `irregular timestamps give phase times in seconds`: the same rep sampled at alternating 20/46 ms gaps → the same durations ±0.1 s.
- [ ] **Step 2: Run** `flutter test test/unit/breakdown/rep_segmenter_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** it again. Expected: PASS.
- [ ] **Step 5: Commit** `git commit -m "Find reps and phases in a recorded set"`.

### Task 6: Rep breakdown: checks, scores, speeds and the headline fix

**Files:**
- Create: `lib/features/form_coach/analysis/set_analysis.dart`, `check_runner.dart`, `kinematics.dart`, `headline.dart`, `set_analyzer.dart`
- Test: `test/unit/breakdown/set_analyzer_reps_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 3, 4 and 5.
- Produces (`set_analysis.dart`):
  - `enum DisplayUnit { degrees, cm, seconds, percent, torsoPercent, perMinute }`
  - `String formatValue(double v, DisplayUnit u, CoachLanguage lang)`:
    - `112°`
    - `3.4 cm`: 1 decimal under 10, else whole numbers
    - `0.9 s`
    - `18%`
    - `18% of torso` (hi `धड़ का 18%`)
    - `164/min`
  - `enum CheckStatus { passed, failed, notChecked }`
  - `class CheckInfo { id, Phrase label, Phrase cue, int priority, DisplayUnit? unit, double? atLeast, double? atMost }`. Targets are in display units.
  - `class CheckResult { String id; CheckStatus status; double? value; Phrase? reason; }`
  - `class RepResult { int number; Duration start, end; Duration? workAt; int score; Map<MovePhase, Duration> phaseTimes; double? peakSpeed, avgSpeedUp, speedVsFirst; List<CheckResult> checks; }`. Speeds are in m/s; speedVsFirst is a fraction (e.g. −0.09).
  - `class Headline { final String en, hi; String of(CoachLanguage l); }`
  - `class AnalysisSeries { List<Duration> times; List<PoseView?> poses; List<double?> pointHeight; DisplayUnit heightUnit; List<double?> speed; List<MovePhase?> phaseAt; List<int?> repAt; int frameAt(Duration t); List<LiveReading> liveAt(int frame); }`
  - `class LiveReading { Phrase label; double? value; DisplayUnit unit; Set<Joint> joints; }`
  - `class SetAnalysis`. Fields:
    - `String exercise`, `AnalysisKind kind`, `CameraView? view`, `double? cmPerPixel`
    - `Duration duration`, `int score`
    - `List<RepResult> reps`. For holds and cyclic sets, these are 10-s blocks.
    - `List<CheckInfo> checks`, `Headline headline`, `List<Phrase> notes`
    - `Map<MovePhase, Phrase> phaseNames`, `Phrase pointLabel`
    - `double? cadence`, `Duration? holdTime`, `double? goodFormShare`
    - `AnalysisSeries? series`. Not persisted.
- `Future`-free entry point (`set_analyzer.dart`): `SetAnalysis analyzeSet({required String exercise, required FormProgram? program, required PoseTrack track, double? heightCm})`. Task 7 adds the hold, cyclic and custom paths; this task does `reps`.
- `check_runner.dart`: `CheckResult runCheck(FormCheck c, {required List<PoseView> frames, required List<Duration> times, required PoseView turn, required Motion repMotion, required List<int> moving, required double torsoCmPerUnit})`. How each timing is judged is in the spec's "Checks" section.
  - "Worst" = max when the target has only `atMost`, min when it has only `atLeast`, otherwise the value furthest outside.
  - A passed frame check reports the median.
  - torso values are converted to cm by `value × torsoPx(pose) × cmPerPixel`. Without calibration they become torsoPercent (×100).
- `isTempo` checks are skipped. A synthesized check `lowering_time` (label "Lowering time" / hi) is added when the profile has `eccentric` and `tempo`. It fails when the eccentric phase is under `tempo.min`. Its cue is the profile's `slowerCue`, default "Lower slower".
- Headline (`headline.dart`) for the first failed check, ranked by priority, then the number of reps failed, then relative miss:
  - tempo, en: `"{slowerCue}: {median failed lowering} s down, aim for {min} to {max} s ({reps})"`
  - others, en: `"{cue}. Measured {worst}, aim {≤|≥} {target} ({reps})"`
  - `{reps}` = `all reps` | `rep 3` | `reps 2–4` (consecutive) | `3 of 5 reps`
  - Hindi mirrors it: `"{cue}। मापा गया {worst}, लक्ष्य {≤|≥} {target} ({reps})"`, with `सभी रेप` | `रेप 3` | `रेप 2–4` | `5 में से 3 रेप`. Tempo: `"{slowerCue.hi}: {x} सेकंड में नीचे, लक्ष्य {min} से {max} सेकंड ({reps})"`.
  - Nothing failed: `"Clean set. Keep this tempo. Best rep {b}, lowest {w}."` / `"बढ़िया सेट। यही रफ़्तार रखें। सबसे अच्छा रेप {b}, सबसे कम {w}।"`
  - No reps: `"No reps found. Keep your whole body in view and the phone still."` (hi equivalent); score 0.
- Notes: the program's `limited` phrase if set. If `decideView` ≠ any `program.views`: `"Filmed from the {front|side}; this exercise is best checked {side-on|from the front}. Checks that need that view were skipped."` If calibration is null: `"Add your height in Profile to see centimetres and speed."`
- [ ] **Step 1: Write failing tests** (Barbell Curl program, `curlTrack`, height 175):
  - `four clean curls`: `[CurlRep()]×4` → `reps.length == 4`, every score 100, headline starts `Clean set.`
  - `fast lowering is the headline`: `lowerS: 0.6` ×4 → `lowering_time` failed in all reps; `headline.en == 'Lower slower: 0.6 s down, aim for 1.5 to 3 s (all reps)'`; rep score 94.
  - `half reps`: `topForearm: 60` ×4 → check `top` failed in all reps; headline.en starts with the program's `_curlUp` cue and contains `aim ≤ 75°` and `(all reps)`; score 88.
  - `leaning back is a technique fault`: `torsoAtTop: -25` in reps 2–4 → `lean_back` failed in reps 2,3,4 and passed in rep 1, headline ends `(reps 2–4)`, rep 2 score 85.
  - `unseen joints are not checked, not passed`: Barbell Row program, a row track with ear likelihood 0 → `back_flat` notChecked in every rep.
  - `values carry units`: the `bottom` check value is in degrees ≥ 145 when passed; `CheckInfo('bottom').atLeast == 145`.
  - `speed slows over the set`: lift times 0.8, 0.9, 1.0, 1.2 s → `reps.last.speedVsFirst! < 0`, and peakSpeed > 0 in m/s (between 0.1 and 5).
  - `without height values are torso percent and speed is null`: heightCm null → `cmPerPixel == null`, every rep's `peakSpeed == null`, notes contain the "Add your height" phrase, and torso-unit checks report `DisplayUnit.torsoPercent`.
  - `wrong view gives a note and notChecked`: frontBody-based squat-like track run through the Barbell Curl program → a note contains `Filmed from the front`, side-only checks notChecked.
  - `no reps`: a static standing track → reps empty, score 0, headline `No reps found…`.
  - `series follows the video`: `series.frameAt(t)` returns the frame at or before `t`; `liveAt` gives "Elbow" first, with a value in degrees.
- [ ] **Step 2: Run** `flutter test test/unit/breakdown/set_analyzer_reps_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the five files.
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: Commit** `git commit -m "Analyse reps: checks with measured values, scores, speeds and the main fix"`.

### Task 7: Holds, cardio and custom exercises

**Files:**
- Create: `lib/features/form_coach/analysis/custom_profile.dart`
- Modify: `analysis/set_analyzer.dart`, `analysis/headline.dart`
- Test: `test/unit/breakdown/set_analyzer_other_test.dart`

**Interfaces:**
- Produces:
  - **Hold path** (`kind == hold`):
    - **Hold window:** the frames where the required joints are seen.
    - **holdTime:** first to last frame of that window.
    - **Faults:** runs of a faulted check ≥ 0.5 s.
    - **goodFormShare:** the share of the window with no fault.
    - **Blocks and score:** 10-s blocks with score = round(100 × the block's good share); set score = round(100 × goodFormShare).
    - **Headline:** `"{cue}. Measured {worst}, aim {≤|≥} {target}, for {f} s of {h} s"` (hi: `"…, {h} सेकंड में से {f} सेकंड"`).
  - **Cyclic path:**
    - **Pivots:** from `program.driver ?? analysis.cycle`.
    - **Count:** pivots when `countPivots` (steps), else segmented cycles (`segmentReps`).
    - **cadence** = count / active seconds × 60.
    - **Blocks:** 10 s each. Frame checks fail a block at ≥ 0.5 s of fault; per-cycle checks (atPeak/perRep) fail a block when they fail in ≥ 50% of its cycles.
    - **Score:** block score = 100 − penalties; set score = mean.
    - **Headline:** the same "Measured … aim …" form with `({n} of {m} blocks)`. Notes always include `"Cadence {x}/min"`.
  - **Custom path** (`program == null`):
    - **`AutoProfile autoProfile(PoseTrack t, BodySide near)`:** picks the angle with the largest p95−p5 range among elbow, knee and hip angle and armRaise (each side).
    - **Direction:** workIsLower = whether the median of the first 0.5 s is above the clip's median value.
    - **minRange:** max(25, 0.5 × range).
    - **Point:** wrist for elbow/armRaise, ankle for knee, shoulder for hip.
    - **Phases:** Start / Move / Turn / Return. No eccentric.
    - **Synthesized checks:**
      - `range_kept` ("Same range every rep"): the rep's range ≥ 85% of the best rep's; unit °.
      - `even_pace` ("Even pace"): the rep's duration within ±35% of the median rep; unit s.
      - `controlled` ("Controlled"): both moving phases ≥ 0.5 s; unit s.
    - **Note:** `"MyFit doesn't know this exercise's form rules, so it checks range, pace and control."`
- [ ] **Step 1: Write failing tests:**
  - `plank hold with sagging hips`: 30 s of `plankBody()`, `hipDrop: 70` from 12 s to 20 s → holdTime 30 s ±0.2; goodFormShare ≈ 0.73 ±0.03; score 73 ±3; headline.en starts with `Hips are sagging` and ends `for 8 s of 30 s`.
  - `treadmill cadence`: 20 s of side bodies with ankles swapping 2.8×/s → cadence 168 ±6, 2 blocks, kind cyclic.
  - `cycling counts pedal strokes`: the knee angle cycles 1.5/s for 20 s → cadence 90 ±4.
  - `custom exercise finds the moving joint`: program null, 3 squat-like reps (sideBody thigh 0↔80) → 3 reps; check ids `{range_kept, even_pace, controlled}`; notes contain the "doesn't know this exercise" phrase.
  - `custom half rep fails range_kept`: reps 1–2 full, rep 3 at 50% → rep 3 `range_kept` failed.
- [ ] **Step 2: Run** `flutter test test/unit/breakdown/set_analyzer_other_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: Commit** `git commit -m "Analyse holds, cardio and custom exercises"`.

### Task 8: Saving breakdowns

**Files:**
- Create: `lib/features/form_coach/analysis/form_analysis_repository.dart`
- Modify: `set_analysis.dart` (JSON), `core/database/app_database.dart` (v5), and the backup service if it lists tables itself
- Test: `test/database/form_analysis_repository_test.dart`, `test/unit/breakdown/set_analysis_json_test.dart`

**Interfaces:**
- Produces:
  - `Map<String, Object?> SetAnalysis.toJson()` / `factory SetAnalysis.fromJson(Map<String, Object?>)`. `series` is not serialized (null after a load); Phrases are `{en, hi}`.
  - Schema v5. Table `form_analyses(id INTEGER PRIMARY KEY AUTOINCREMENT, exercise_id INTEGER NOT NULL REFERENCES exercises(id) ON DELETE CASCADE, created_at TEXT NOT NULL, kind TEXT NOT NULL, view TEXT, reps INTEGER NOT NULL, score INTEGER NOT NULL, duration_ms INTEGER NOT NULL, summary_json TEXT NOT NULL)` plus index `(exercise_id, created_at)`. Created in `_createTables` and in `_addV5Schema` (when `from < 5`); `'form_analyses'` is appended to `tables` after `exercises`' dependants.
  - `class SavedAnalysis { int id; int exerciseId; DateTime createdAt; SetAnalysis analysis; }`
  - `class FormAnalysisRepository`, with `final formAnalysisRepositoryProvider = Provider((ref) => FormAnalysisRepository(ref.watch(databaseProvider)))`:
    - `Future<int> save(int exerciseId, SetAnalysis a, {DateTime? at})`
    - `Future<List<SavedAnalysis>> listFor(int exerciseId)` (newest first)
    - `Future<SavedAnalysis?> get(int id)`
    - `Future<void> delete(int id)`
  - `final breakdownsForExerciseProvider = FutureProvider.family<List<SavedAnalysis>, int>` (watches `workoutRevisionProvider`).
- [ ] **Step 1: Write failing tests:**
  - `json round trip`: the analysis from Task 6's fast-lowering test → fromJson(toJson) has the same score, reps, check statuses/values, headline and notes; `series == null`.
  - `save, list newest first, get, delete`.
  - `deleting an exercise deletes its breakdowns`: a custom exercise with one breakdown → delete exercise → `listFor` empty.
  - `upgrade from v4 creates the table`: open a v4 database file (built by running the v4 `_createTables` via the existing upgrade-test pattern in `test/database/repositories_test.dart`), reopen at v5 → `save` works.
  - `backup includes breakdowns`: export + import through the backup service → the breakdown is still there. A backup made before v5 (without the table) still imports.
- [ ] **Step 2: Run** `flutter test test/database/form_analysis_repository_test.dart test/unit/breakdown/set_analysis_json_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: Commit** `git commit -m "Save set breakdowns"`.

### Task 9: Reading poses from a video file

**Files:**
- Create: `lib/features/form_coach/device/video_frames.dart`, `device/video_pose_tracker.dart`, `android/app/src/main/kotlin/com/saranshjais/myfittracker/VideoFrameReader.kt`
- Modify: `MainActivity.kt` (register channel `myfit/video_frames`), `ios/Runner/AppDelegate.swift`, `device/pose_camera.dart` (make `toPoseFrame` reusable: it already is public)
- Test: `test/unit/breakdown/video_pose_tracker_test.dart`

**Interfaces:**
- Produces:
  - `class VideoInfo { final int width, height, rotation; final Duration duration; final int frameCount; final double fps; }`. `width`/`height` are the decoded, unrotated size after downscaling; `rotation` is 0/90/180/270.
  - `enum FrameFormat { nv21, bgra8888 }`
  - `class VideoFrame { final Duration time; final Uint8List bytes; final int bytesPerRow; }`
  - `abstract class VideoFrameSource { Future<VideoInfo> open(String path, {required int step}); Future<List<VideoFrame>> next(int max); FrameFormat get format; Future<void> close(); }`. `next` returns `[]` at the end. Device implementation: `ChannelVideoFrameSource` (methods `open`, `next`, `close`). Errors become `VideoReadException(String message)`.
  - `abstract class PoseFrameDetector { Future<PoseFrame?> detect(VideoFrame f, VideoInfo info, FrameFormat format); Future<void> close(); }`. `MlKitFrameDetector(TrackAccuracy accuracy)` builds `InputImage.fromBytes` with rotation from `info.rotation` and maps with `toPoseFrame`, using the upright size (w/h swapped for 90/270) and `f.time`.
  - `enum TrackAccuracy { best, faster }` (step 1 / 2)
  - `class TrackingCancelled implements Exception {}`
  - `class VideoPoseTracker { VideoPoseTracker({required VideoFrameSource Function() source, required PoseFrameDetector Function(TrackAccuracy) detector}); Future<PoseTrack> track(String path, {required TrackAccuracy accuracy, void Function(int done, int total)? onProgress, bool Function()? isCancelled}); }`. It pulls batches of 8, closes the source and detector in `finally`, and caps the video at 3 minutes (`VideoReadException('Pick a video under 3 minutes.')`).
  - `final videoPoseTrackerProvider = Provider<VideoPoseTracker>(...)`
- Android `VideoFrameReader` (Kotlin):
  - **Decoding:** `MediaExtractor` + `MediaCodec` decoder, ByteBuffer output, `getOutputImage()` YUV_420_888 → NV21, respecting rowStride/pixelStride.
  - **Downscale:** an integer factor so the long side ≤ 1280, averaging nothing (plain subsampling).
  - **Timing and step:** `presentationTimeUs` as the time; keep every `step`th frame.
  - **Rotation:** from `KEY_ROTATION` (or `MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION`).
  - **Threading:** decoding runs on a dedicated `HandlerThread`; replies on the main thread.
  - **Content URIs:** `content://` paths are opened via `setDataSource(context, uri, null)`.
- iOS `VideoFrameReader` (Swift, in AppDelegate.swift):
  - **Decoding:** `AVAssetReader` + `AVAssetReaderTrackOutput`, `kCVPixelFormatType_32BGRA`, with output width/height scaled so the long side ≤ 1280.
  - **Rotation:** from `preferredTransform`.
  - **Registration:** in `didInitializeImplicitFlutterEngine` via `engineBridge.pluginRegistry.registrar(forPlugin: "VideoFrameReader")`.
- [ ] **Step 1: Write failing tests** (`FakeFrameSource` with N frames at given times; `FakeDetector` returning `sideBody()` and recording the infos it was given):
  - `tracker turns frames into a pose track`: 30 frames at 33 ms → 30 TrackFrames with the same times, and `imageSize == Size(width, height)` for rotation 0.
  - `tracker swaps size for rotated video`: `VideoInfo(width: 1280, height: 720, rotation: 90)` → `track.imageSize == Size(720, 1280)`.
  - `faster asks for every second frame`: the source's `open` is called with `step: 2` for `TrackAccuracy.faster`.
  - `tracker pulls in batches and can be cancelled`: 5400 frames; `next` is never asked for more than 8; `isCancelled` true after 20 frames → throws `TrackingCancelled`, and the source and detector are closed.
  - `progress counts up to the total`: callbacks are monotonic and the last one is `(total, total)`.
  - `too long videos are refused`: duration 3 min 1 s → `VideoReadException`.
- [ ] **Step 2: Run** `flutter test test/unit/breakdown/video_pose_tracker_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the Dart side, then the Kotlin and Swift readers.
- [ ] **Step 4: Run** `flutter test` (all pass), then `flutter build apk --debug`. Expected: builds (Kotlin compiles).
- [ ] **Step 5: Commit** `git commit -m "Read poses from a video file on the phone"`.

### Task 10: Starting a breakdown: setup, recording, progress

**Files:**
- Create: `screens/analyse_setup_sheet.dart`, `screens/record_set_screen.dart`, `screens/analysing_screen.dart`
- Modify: `core/routing/app_router.dart`, `exercises/exercise_detail_screen.dart` (new `AnalyseSetCard` for every exercise, including custom), `workout/screens/session_screen.dart` (an analytics icon next to the form-check icon, for every exercise)
- Test: `test/widget/analyse_flow_test.dart`

**Interfaces:**
- Produces:
  - `Future<void> showAnalyseSetup(BuildContext context, WidgetRef ref, {required Exercise exercise, int? sessionExerciseId})`. The sheet has:
    - **Video source:** Record a set / Pick a video.
    - **Height:** in cm or ft/in per the units setting, pre-filled from `profileProvider`; if empty, a "Save to my profile" checkbox (default on).
    - **Accuracy:** Best / Faster.
    - **Setup tip:** `program.setup` (or "Film side-on, whole body in view, phone still").
    - **Start.**
  - `abstract class VideoPicker { Future<String?> pick(); }`, with `DeviceVideoPicker` (file_picker `FileType.video`) and `videoPickerProvider`.
  - `RecordSetScreen(exercise)`:
    - **Camera:** back camera by default, switchable, `enableAudio: false`, `startVideoRecording`.
    - **Recording:** a 3-2-1 countdown with the setup tip on screen; Stop; a 2-minute cap.
    - **Result:** pops with the file path.
    - **Testing:** the camera comes from `recordCameraFactoryProvider` so tests can replace it.
  - Route `/breakdown/new`, `extra: BreakdownRequest(exerciseId, path, accuracy, heightCm, sessionExerciseId)` → `AnalysingScreen`:
    - **Progress:** "Tracking 33 points · frame {n} of {total}" with a progress bar and Cancel.
    - **Errors:** shown with Try again / Back.
    - **When done:** runs `analyzeSet`, saves through `FormAnalysisRepository`, bumps `workoutRevisionProvider`, then `context.pushReplacement('/breakdown/view', extra: BreakdownView(...))`.
  - `class BreakdownView { final Exercise exercise; final SetAnalysis analysis; final String? videoPath; final int? savedId; final int? sessionExerciseId; }`
- [ ] **Step 1: Write failing widget tests** (`pumpApp`; override `videoPickerProvider` with a fake returning `'/tmp/x.mp4'` and `videoPoseTrackerProvider` with a tracker over a fake source and detector producing 4 clean curls):
  - `every exercise offers Analyse a set`: Barbell Curl's page and a custom exercise's page both show the `Analyse a set` card.
  - `setup is pre-filled with the profile height`: profile 175 cm → the field shows `175`.
  - `picking a video runs the analysis and shows the breakdown`: tap card → Pick a video → Start → progress text `Tracking 33 points` appears → after settling, a breakdown with `BARBELL CURL` and `100` is shown, and the repository holds 1 breakdown.
  - `cancelling returns to the exercise`.
  - `missing height asks and saves to profile`: profile without height → enter 180 → Start → the profile's heightCm becomes 180.
- [ ] **Step 2: Run** `flutter test test/widget/analyse_flow_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Until Task 11, `/breakdown/view` may render a minimal placeholder showing the name and score.
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: Commit** `git commit -m "Start a set breakdown from a recorded or picked video"`.

### Task 11: The breakdown screen

**Files:**
- Create: `screens/breakdown_screen.dart`, `screens/breakdown/breakdown_playback.dart`, `overlay_painter.dart`, `height_graph.dart`, `dashboard.dart`
- Modify: `app_router.dart` (`/breakdown/view` → `BreakdownScreen`)
- Test: `test/widget/breakdown_screen_test.dart`

**Interfaces:**
- Produces:
  - `abstract class BreakdownPlayback { ValueListenable<Duration> get position; Duration get duration; Size get videoSize; bool get isPlaying; Future<void> play(); Future<void> pause(); Future<void> seek(Duration t); Future<void> setSpeed(double s); Widget buildVideo(); Future<void> dispose(); }`. Implementations: `VideoBreakdownPlayback(path)` (video_player, looping) and `breakdownPlaybackFactoryProvider` (tests override it). With no video (a saved breakdown), the screen goes straight to the report.
  - `BreakdownScreen(view: BreakdownView)` lays out a reel-style column:
    1. Header: the exercise name in caps, score `/100` (colour ≥ 85 accent, ≥ 70 warning, else error), the speed now `x.xx m/s` with ▲ rising / ▼ lowering, the view and rep "rep 3 of 4".
    2. Phase tabs (the 4 names; the current phase is highlighted).
    3. Rep cards: score plus a mini bar; the current rep is outlined; a tap seeks to the rep start.
    4. `HeightGraph` (CustomPainter): point height over time, rep bands, phase tint, playhead and a speed strip beneath.
    5. Headline banner (error colour) and a speaker button.
    6. Two columns: **Now** (numbered live values) | **Rep N checks** (status icon, label, value; notChecked greyed with its reason).
    7. "Rep N numbers" (phase times, peak speed, avg speed up, vs rep 1).
    8. Video with `OverlayPainter`:
       - skeleton (reusing `SkeletonPainter.bones`)
       - failed-check joints in the error colour for the current rep
       - numbered markers on the live-value joints
       - a dotted trail of the tracked point over the last 1.5 s
       - the reference line (dotted "hip line" horizontal at the start hip height, or a "centre line" vertical)
    - Controls: play/pause, 0.25×/0.5×/1×, Details (→ report), and `actions` slots for Task 12.
  - **Holds and cyclic sets:** the rep cards become 10-s blocks, and the header shows the hold time or cadence instead of rep x of y.
  - **Phone width:** the layout fits 360×780 logical px without overflow. The dashboard scrolls if needed, and the video keeps ≥ 40% of the height.
- [ ] **Step 1: Write failing widget tests** (`FakePlayback` with a `ValueNotifier<Duration>`; the analysis from Task 6's `leaning back` case):
  - `shows name, score, reps and the fix`: the texts `BARBELL CURL`, the set score, 4 rep cards, and the headline text.
  - `tapping a rep card seeks to that rep`: tap rep 3 → `fake.seeks.last == analysis.reps[2].start`.
  - `the dashboard follows the video`: set the position inside rep 2's `back` phase → the `Lower` tab is highlighted, the checks header reads `Rep 2 checks`, and `lean_back` shows as failed with a ° value.
  - `not-checked checks are shown as such`: Barbell Row with an unseen ear → `Back flat` row shows `Not checked`.
  - `no overflow at phone width`: no `FlutterError` for overflow at 360×780.
  - `plank shows hold time and blocks`.
- [ ] **Step 2: Run** `flutter test test/widget/breakdown_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: Commit** `git commit -m "Show the set breakdown over the video"`.

### Task 12: Save video, log reps, read it out, and history

**Files:**
- Create: `screens/breakdown_report_screen.dart`
- Modify: `breakdown_screen.dart`, `workout/session_controller.dart`, `exercises/exercise_detail_screen.dart` (`BreakdownHistoryCard`), `app_router.dart` (`/breakdown/:id` → report)
- Test: `test/widget/breakdown_actions_test.dart`, `test/unit/workout_log_from_breakdown_test.dart`

**Interfaces:**
- Produces:
  - `SessionController.logFromBreakdown(int sessionExerciseId, {int? reps, int? seconds}) → Future<String?>`:
    - Fills the first not-completed set whose reps (or duration) is empty, keeping its weight; otherwise `addSet` then fills the new set.
    - Returns null on success or a message.
    - The button reads `Log 4 reps` (reps kind) or `Log 0:32` (hold, seconds = holdTime); it is hidden for cyclic sets and when not opened from a session.
  - **Save video** (visible when `screenRecordingSupportedProvider` is true; defaults to `Platform.isAndroid`):
    - `screenRecorder.start(withSound: false)`, then clean mode (controls hidden), seek 0, speed 1×, play.
    - When the position reaches the end: `stop()`, then `context.push('/form-check/video', extra: …)` with the title `'{Exercise} breakdown'`.
    - A start error shows a snack.
  - **Speak:** `coachVoice.say('{score} out of 100. {headline}')` in the coach language (Hindi: `'100 में से {score}। {headline.hi}'`).
  - `BreakdownReportScreen(savedId | analysis)`: a scrollable report with the score, headline, notes, the per-rep table (score, phase times, speeds), and each check with its value per rep. Shows the date. Has Delete for saved breakdowns.
  - `BreakdownHistoryCard(exerciseId)`: hidden when the list is empty. It shows the last score with its date, a trend line of the last 10 scores (fl_chart `LineChart`, as in `progress/charts.dart`), and a "See all" list that opens `/breakdown/:id`.
- [ ] **Step 1: Write failing tests:**
  - `logFromBreakdown fills the empty set`: a session with Barbell Curl and 3 empty sets → `reps: 8` → set 1 reps 8, weight unchanged.
  - `logFromBreakdown adds a set when all are filled`.
  - `logFromBreakdown logs seconds for holds`: a Plank set gets durationSeconds 32.
  - `Save video records one playthrough`: a fake recorder; tap Save video → `start` called → position set to the end → `stop` called → the route is `/form-check/video`.
  - `Save video is hidden without screen recording`.
  - `speaker reads score and fix`: fake voice → the said text starts with `94 out of 100.`
  - `exercise page shows the last breakdown`: seed 2 breakdowns → the card shows the newest score; tap → the report shows the headline.
- [ ] **Step 2: Run** `flutter test test/widget/breakdown_actions_test.dart test/unit/workout_log_from_breakdown_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: Commit** `git commit -m "Save, log, read out and revisit set breakdowns"`.

### Task 13: Docs and end-to-end check

**Files:**
- Modify: `README.md` (a feature bullet, the tech table row, the design notes, the manual test steps, the database table)

- [ ] **Step 1: Update the README:**
  - **Set breakdown:** what it shows and that it covers every exercise.
  - **Limits:** a still phone; cm are right in the body's plane; the tracked point is a body point.
  - **Privacy:** the video stays on the phone and only numbers are saved.
  - **Saving:** Save video is Android-only.
- [ ] **Step 2: Static checks and tests.** Run `flutter analyze`. Expected: `No issues found!` Run `flutter test`. Expected: `All tests passed!`
- [ ] **Step 3: Release build.** Run `flutter build apk --release`. Expected: `Built build/app/outputs/flutter-apk/app-release.apk`.
- [ ] **Step 4: Emulator end-to-end.**
  - **Test clips:** crop the reel's row clip (0–6 s, y 540–1280) and its pull-up clip (6–10 s) with ffmpeg into the scratchpad.
  - **Run:** `adb push` them to `/sdcard/Movies`, then launch `careplus_emulator` and run the app.
  - **Analyse:** One-Arm Dumbbell Row → Analyse a set → Pick a video → the clip → Start.
  - **Expect:** the progress completes; the breakdown shows ≥ 2 reps, the overlay sits on the body, the graph follows playback, and tapping rep 2 seeks; Save video asks for screen-recording permission.
  - **Record:** take screenshots as evidence.
- [ ] **Step 5: Commit** `git commit -m "Document set breakdowns"`.
