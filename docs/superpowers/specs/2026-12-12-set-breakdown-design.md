# Set breakdown: video analysis of a recorded set

Date: 2026-12-12 · Status: approved in conversation

## Intent

After a set, the user wants hard numbers on how it went, not just the live
coach's voice cues: a score per rep, how long each phase took, real
centimetres and speeds, which checks passed in each rep, and one clear,
specific thing to fix. Reference: a reel ("Claude is the new personal
trainer") that shows a recorded dumbbell row / curl / pull-up played back
under a dashboard of exactly this.

The user's own words added two requirements:
- **It must work for every exercise**, not just a few. Holds, cardio and
  custom exercises included.
- **It must "tell properly".** Every verdict shows the measured number and
  the target. The main fix is specific ("Lower slower: 0.6 s down, aim for
  2 s"). Anything that could not be seen is shown as *not checked*, never as
  passed.

## Goals

1. Analyse a set from a video: one recorded in the app, or one picked from
   the gallery. All processing happens on the phone.
2. A breakdown screen that plays the video with joint lines and numbered
   measured points, under a dashboard that follows the video:
   - exercise and set score out of 100, speed now (m/s) and its direction
   - the current phase (e.g. stretch | pull | squeeze | lower)
   - a score card per rep; tap one to jump to that rep
   - a graph of the tracked point's height in cm, with rep bands and a playhead
   - the headline fix
   - live values for the current moment
   - the current rep's checks, each with its measured value
   - the current rep's numbers (phase times, peak/average speed, speed vs rep 1)
3. Coverage of all 53 bundled exercises plus custom ones:
   - **Rep exercises:** full breakdown as above.
   - **Holds** (Plank, Side Plank): hold time, share of time in good form,
     a timeline of faults with their measured values, and a score.
   - **Cyclic cardio** (Treadmill Run, Brisk Walk, Jump Rope, Cycling,
     Rowing Machine): cadence (steps / jumps / strokes per minute), posture
     checks over 10-second blocks shown as the cards, and a score.
   - **Custom exercises:** the main moving joint is found automatically.
     Reps, tempo and speed are measured, and three generic checks run (range
     kept, even pace, controlled), with a clear note that exercise-specific
     form rules are unknown.
4. Centimetres from the user's height, taken from the profile; if it's empty,
   the user is asked once and can save it there.
5. **Save video** (Android): screen-record the breakdown playing once, then
   reuse the existing review screen to save to the gallery or share.
6. Every breakdown's numbers are saved. The exercise page shows the last
   score and the trend, and can open past breakdowns (numbers only).
7. Opened from a live workout: **Log N reps** adds the set with that rep count.
8. Fix text and check labels in the coach language (English/Hindi). A
   speaker button reads out the score and the headline fix.

## Non-goals

- Changing the live coach. It keeps working as it does, without rep
  counting. Shared engine code may gain fields, but live behaviour stays
  identical.
- Rendered video export (option 3 in the conversation). Saving a video stays
  Android-only and goes through screen recording.
- Keeping the analysed video inside the app. Saved breakdowns keep numbers
  only. The video is kept only through Save video → gallery (same privacy
  stance as today).
- Bar-path / equipment tracking. The tracked point is a body point (wrist
  for "dumbbell height"), labelled honestly, e.g. "Wrist height (≈ dumbbell)".

## Anti-goals (would be a failure even if it "works")

- A check shown as passed when the joint wasn't visible or the check couldn't
  run.
- Scores or fixes without the number behind them.
- Rep counts that jump around on noise. Fidgeting and racking the weight
  must not create reps.
- A breakdown that nags about good form: thresholds stay as lenient as the
  live coach's.

## Constraints

- Flutter app, Riverpod, sqflite, go_router, ML Kit pose detection (on
  device, no internet permission), existing dark neon-green design.
- Android is the main target and can be tested here (emulator). iOS builds in
  CI only: the Swift side can't be compiled or run locally.
- The engine stays camera-free and unit-tested with stick-figure poses
  (`test/helpers/pose_bodies.dart`).

## Approaches considered

How the video becomes poses:
1. **Native frame decoder + Dart ML Kit (chosen).** Kotlin
   (MediaExtractor/MediaCodec → NV21) and Swift (AVAssetReader → BGRA) hand
   frames in small batches to Dart, which runs the same ML Kit detector the
   live coach uses. One detection path, bounded memory, full 30 fps.
2. Thumbnail plugin per timestamp (e.g. `video_thumbnail`). No native code,
   but it decodes from the previous keyframe for every frame: minutes for a
   short clip.
3. Native ML Kit inside Kotlin/Swift. Fastest, but the pose mapping would
   exist twice and a separate ML Kit dependency would be needed per platform.

How the video is saved: the user picked **screen recording** (reuses the
existing recorder and review screen). Rendered export was declined for now.

## Design

### Pipeline
`video file → VideoFrameSource (native) → PoseTrack (Dart, ML Kit) → SetAnalysis (pure Dart) → BreakdownScreen`

- **Accuracy toggle:** Best = every frame with the accurate model; Faster =
  every second frame with the base model. Progress reads "Tracking 33 points
  · frame 21 of 238" and can be cancelled.
- **Offline smoothing:** zero-lag (centred) smoothing, because the whole clip
  is known up front.
- **View and near side:** decided once over the whole clip, by majority, not
  frame by frame.

### Calibration (cm per pixel)
The pixel stature comes from body segments, so it also works when the person
never stands up straight (bench, plank, rows). Take the longest seen length
of thigh, shank, upper arm, forearm and torso (shoulder→hip), divide each by
its standard share of height (Drillis–Contini ratios), and take the median.
Then cm/px = height ÷ stature px.

The camera must stay still. Distances are only right in the person's plane,
and this is stated in the help text.

### Reps and phases
- **Finding reps:** the program's `Driver` signal, smoothed, is split into
  turning points with prominence ≥ `minRange` (hysteresis over the whole
  clip). A rep is rest → work → rest. A clip that starts at the work end (a
  deadlift from the floor) still counts its first rep.
- **Four phases:** pause at rest, moving into work, pause at work, moving back.
  A pause is time spent within 10% of the range from the turning point.
- **Phase names per exercise:** e.g. stretch/pull/squeeze/lower for rows,
  lift/squeeze/lower for curls, descend/bottom/drive up/lockout for squats.
  Each program also says which moving phase is the **lowering** (eccentric)
  one, so the tempo verdict reads "lowering time".
- **Tempo targets per exercise:** default lowering 1.5–3 s for strength
  moves. Ballistic and cardio moves (kettlebell swing, burpee, jump rope)
  have no lowering target.

### Checks, measured and labelled
`FormCheck` gains:
- `label`: a short positive name in English and Hindi, e.g. "Full stretch at
  the bottom".
- `measure`: returns the value behind the verdict, with a unit (degrees,
  torso lengths → shown as cm once calibrated, seconds, percent), and null
  when it can't be measured.
- `target`: shown as text, e.g. "≥ 145°".

The shared helpers (`rangeCheck`, `leanForward`, `noSwing`, `hipSag`, …) fill
these in automatically. Every hand-written check in the programs gets them
added. The live coach ignores the new fields.

How checks run over a rep:
- `always` / `whileMoving`: run on every frame of the rep. The check fails
  when the fault lasts ≥ 0.5 s in total. The value shown is the worst one.
- `atPeak` / `atRest`: run on the pose at the turning point.
- `perRep`: run with the stats of the rep.
- **Not checked:** the joints weren't seen, or the check doesn't apply to
  this view.
- **Tempo:** the live coach's speed-based tempo checks are replaced in the
  breakdown by phase-time checks ("Lowering time 0.6 s, aim 1.5–3 s").

### Scores
- **Rep score:** 100 minus a penalty per failed check. Safety 25, technique
  15, range 12, detail 6, tempo up to 10 scaled by how far off it is.
  Clamped to 0–100.
- **Set score:** the mean of the rep scores.
- **Holds and cardio blocks:** the share of time in good form, minus safety
  faults.

### Headline fix
The most important failed check (by priority, then how many reps it failed
in, then how far off it was), written with its numbers. Examples:
- "Lower slower: 0.9 s down, aim for 1.5 to 2 s (reps 2–4)"
- "Pull the dumbbell up to your hip: elbow reached 112°, aim ≤ 100° (3 of 4 reps)"

If nothing failed: "Clean set: keep this tempo" plus the best and worst reps.

### Speed and the tracked point
- **Tracked point per program:** wrist for curls, rows, presses and raises;
  shoulder for pull-ups, dips and push-ups; hip for squats, lunges and
  hinges; ankle for leg raises and leg curl/extension.
- **Speed** in m/s, taken from the calibrated, smoothed positions.
- **Per rep:** peak speed, average speed on the way up, and peak vs rep 1 as
  a percentage (velocity loss).

### Screen
- **Layout:** reel-style. The dashboard sits above the video and the video
  with its overlay sits below.
- **Overlay:**
  - the skeleton
  - numbered markers on the joints the live values refer to
  - a dotted trail of the tracked point
  - a reference line ("hip line" / "centre line")
- **Controls:** play/pause, speed (0.25× / 0.5× / 1×), tap a rep to seek.
- **Details:** opens a scrollable full report.
- **Actions:** Save video (Android), Log N reps (from a workout), speak the
  summary.

### Storage
A new table `form_analyses` holds: id, exercise_id, created_at, kind,
view, reps, score, duration_ms and summary_json (per-rep scores, checks,
numbers, headline). It's created through the database's normal migration.
The exercise page gets a "Set breakdowns" card with the last score, the
trend, and the list.

### Entry points
- Exercise page: a new **Analyse a set** card, for every exercise including
  custom ones.
- Live workout: an icon next to the "Check my form" icon.
- Both open a setup sheet: Record a set / Pick a video, the height
  (pre-filled), and Best / Faster.

## Left to the builder

- Exact phase names, tracked points and tempo targets per program.
- The label and Hindi text for every check.
- Exact penalty weights. Keep them lenient and tune them on the test clip.
- Widget layout details within the reel-style structure and the app palette.
