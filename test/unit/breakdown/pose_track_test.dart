import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/analysis/calibration.dart';
import 'package:myfit_tracker/features/form_coach/analysis/pose_track.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';

import '../../helpers/pose_bodies.dart';
import '../../helpers/set_tracks.dart';

Map<Joint, Landmark> _moved(Map<Joint, Landmark> body, Joint j, {double dx = 0, double dy = 0}) => {
  ...body,
  j: Landmark(body[j]!.x + dx, body[j]!.y + dy, z: body[j]!.z, likelihood: body[j]!.likelihood),
};

void main() {
  test('smoothing removes a one-frame spike', () {
    final bodies = [for (var i = 0; i < 15; i++) sideBody()];
    bodies[7] = _moved(bodies[7], Joint.leftWrist, dx: 200);
    final smooth = smoothTrack(trackOf(bodies));
    final expected = sideBody()[Joint.leftWrist]!.x;
    expect(smooth.frames[7].pose!.landmarks[Joint.leftWrist]!.x, closeTo(expected, 5));
  });

  test('smoothing does not lag a steady ramp', () {
    final bodies = [for (var i = 0; i < 15; i++) _moved(sideBody(), Joint.leftWrist, dx: 10.0 * i)];
    final raw = trackOf(bodies);
    final smooth = smoothTrack(raw);
    for (var i = 2; i < 13; i++) {
      expect(
        smooth.frames[i].pose!.landmarks[Joint.leftWrist]!.x,
        closeTo(raw.frames[i].pose!.landmarks[Joint.leftWrist]!.x, 1),
        reason: 'frame $i',
      );
    }
  });

  test('smoothing keeps frames without a person empty', () {
    final smooth = smoothTrack(trackOf([sideBody(), null, sideBody()]));
    expect(smooth.frames[1].pose, isNull);
    expect(smooth.frames, hasLength(3));
  });

  test('decideView', () {
    expect(decideView(trackOf([for (var i = 0; i < 10; i++) sideBody()])), (
      view: CameraView.side,
      near: BodySide.left,
    ));
    expect(
      decideView(trackOf([for (var i = 0; i < 10; i++) sideBody(nearSide: BodySide.right)]))!.near,
      BodySide.right,
    );
    expect(decideView(trackOf([for (var i = 0; i < 10; i++) frontBody()]))!.view, CameraView.front);
    expect(decideView(trackOf([null, null])), isNull);
  });

  test('calibration from body segments', () {
    final track = trackOf([for (var i = 0; i < 10; i++) sideBody()]);
    final c = Calibration.fromTrack(track, 175, near: BodySide.left)!;
    // Thigh 220, shank 200, torso 250, upper arm 150, forearm 140 px: the
    // median stature estimate is the torso's, 250 / 0.288.
    expect(c.cmPerPixel, closeTo(175 / 868.0, 0.002));
    expect(c.cm(100), closeTo(100 * c.cmPerPixel, 1e-12));
  });

  test('calibration needs a plausible height and two segments', () {
    final track = trackOf([for (var i = 0; i < 10; i++) sideBody()]);
    expect(Calibration.fromTrack(track, null, near: BodySide.left), isNull);
    expect(Calibration.fromTrack(track, 80, near: BodySide.left), isNull);
    expect(Calibration.fromTrack(track, 300, near: BodySide.left), isNull);
    final torsoOnly = trackOf([
      for (var i = 0; i < 10; i++)
        {
          for (final e in sideBody().entries)
            if (const {Joint.leftShoulder, Joint.rightShoulder, Joint.leftHip, Joint.rightHip}.contains(e.key))
              e.key: e.value,
        },
    ]);
    expect(Calibration.fromTrack(torsoOnly, 175, near: BodySide.left), isNull);
  });

  test('a curl track moves the wrist up and down', () {
    final track = curlTrack(reps: const [CurlRep()]);
    final ys = [for (final f in track.frames) f.pose!.landmarks[Joint.leftWrist]!.y];
    expect(ys.reduce((a, b) => a < b ? a : b), lessThan(ys.first - 100));
    expect(track.duration, greaterThan(const Duration(seconds: 4)));
  });
}
