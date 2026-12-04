import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../engine/pose.dart';

/// Called for every analysed camera frame. [frame] is null when no person is
/// in the picture.
typedef PoseListener = void Function(PoseFrame? frame, Duration time);

/// The live camera plus body tracking. Everything runs on the phone.
abstract class PoseCamera {
  /// Opens the camera and starts tracking. Throws [PoseCameraException] with
  /// a message for the user when the camera can't be used.
  Future<void> start(PoseListener onPose);

  /// Closes the camera (app in the background, leaving the screen).
  Future<void> stop();

  /// Switches between the front and back camera.
  Future<void> switchCamera();
  Future<void> dispose();

  /// Size of the upright camera picture, once known. The preview and pose
  /// coordinates both use it.
  Size? get pictureSize;

  /// True for the front camera, whose preview is shown mirror-image.
  bool get mirrored;
  bool get canSwitch;

  /// The live picture, filling the given [pictureSize] box.
  Widget buildPreview();
}

class PoseCameraException implements Exception {
  const PoseCameraException(this.message);
  final String message;
  @override
  String toString() => message;
}

class DevicePoseCamera implements PoseCamera {
  // The base model runs at full camera speed on most phones, which keeps the
  // joint lines in step with the body.
  final _detector = PoseDetector(
    options: PoseDetectorOptions(model: PoseDetectionModel.base, mode: PoseDetectionMode.stream),
  );
  final _clock = Stopwatch()..start();
  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  CameraLensDirection _lens = CameraLensDirection.front;
  PoseListener? _onPose;
  bool _busy = false;
  Size? _pictureSize;

  @override
  Size? get pictureSize => _pictureSize;

  @override
  bool get mirrored => _lens == CameraLensDirection.front;

  @override
  bool get canSwitch => _cameras.map((c) => c.lensDirection).toSet().length > 1;

  @override
  Future<void> start(PoseListener onPose) async {
    _onPose = onPose;
    try {
      _cameras = await availableCameras();
    } on CameraException catch (e) {
      throw PoseCameraException(_describe(e));
    }
    if (_cameras.isEmpty) throw const PoseCameraException('No camera was found on this phone.');
    await _open();
  }

  Future<void> _open() async {
    final camera = _cameras.firstWhere((c) => c.lensDirection == _lens, orElse: () => _cameras.first);
    _lens = camera.lensDirection;
    final controller = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21,
    );
    try {
      await controller.initialize();
      final preview = controller.value.previewSize;
      if (preview != null) _pictureSize = Size(preview.height, preview.width);
      _controller = controller;
      await controller.startImageStream((image) => _analyse(image, camera));
    } on CameraException catch (e) {
      await controller.dispose();
      _controller = null;
      throw PoseCameraException(_describe(e));
    }
  }

  Future<void> _analyse(CameraImage image, CameraDescription camera) async {
    if (_busy) return; // Drop frames while the last one is still being read.
    _busy = true;
    final time = _clock.elapsed;
    try {
      // The app is portrait-only, so the sensor's mounting angle is the
      // only rotation to undo.
      final rotation =
          InputImageRotationValue.fromRawValue(camera.sensorOrientation) ?? InputImageRotation.rotation0deg;
      final plane = image.planes.first;
      final input = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: InputImageFormat.nv21,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
      final turned = rotation == InputImageRotation.rotation90deg || rotation == InputImageRotation.rotation270deg;
      final size = turned
          ? Size(image.height.toDouble(), image.width.toDouble())
          : Size(image.width.toDouble(), image.height.toDouble());
      _pictureSize = size;
      final poses = await _detector.processImage(input);
      _onPose?.call(poses.isEmpty ? null : toPoseFrame(poses.first, size, time), time);
    } catch (e) {
      debugPrint('Pose detection failed: $e');
    } finally {
      _busy = false;
    }
  }

  @override
  Future<void> stop() async {
    final c = _controller;
    _controller = null;
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c.dispose();
  }

  @override
  Future<void> switchCamera() async {
    if (!canSwitch) return;
    await stop();
    _lens = _lens == CameraLensDirection.front ? CameraLensDirection.back : CameraLensDirection.front;
    await _open();
  }

  @override
  Future<void> dispose() async {
    await stop();
    _onPose = null;
    await _detector.close();
  }

  @override
  Widget buildPreview() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return const SizedBox.expand();
    return CameraPreview(c);
  }

  static String _describe(CameraException e) => switch (e.code) {
    'CameraAccessDenied' || 'CameraAccessDeniedWithoutPrompt' || 'CameraAccessRestricted' =>
      'Camera permission is off. Allow the camera for MyFit Tracker in your phone settings to use the form coach.',
    _ => 'The camera could not be opened (${e.description ?? e.code}). Close other camera apps and try again.',
  };
}

const _landmarkJoints = {
  PoseLandmarkType.nose: Joint.nose,
  PoseLandmarkType.leftEar: Joint.leftEar,
  PoseLandmarkType.rightEar: Joint.rightEar,
  PoseLandmarkType.leftShoulder: Joint.leftShoulder,
  PoseLandmarkType.rightShoulder: Joint.rightShoulder,
  PoseLandmarkType.leftElbow: Joint.leftElbow,
  PoseLandmarkType.rightElbow: Joint.rightElbow,
  PoseLandmarkType.leftWrist: Joint.leftWrist,
  PoseLandmarkType.rightWrist: Joint.rightWrist,
  PoseLandmarkType.leftHip: Joint.leftHip,
  PoseLandmarkType.rightHip: Joint.rightHip,
  PoseLandmarkType.leftKnee: Joint.leftKnee,
  PoseLandmarkType.rightKnee: Joint.rightKnee,
  PoseLandmarkType.leftAnkle: Joint.leftAnkle,
  PoseLandmarkType.rightAnkle: Joint.rightAnkle,
  PoseLandmarkType.leftHeel: Joint.leftHeel,
  PoseLandmarkType.rightHeel: Joint.rightHeel,
  PoseLandmarkType.leftFootIndex: Joint.leftToe,
  PoseLandmarkType.rightFootIndex: Joint.rightToe,
};

/// Converts an ML Kit pose to the coach's own joints.
@visibleForTesting
PoseFrame toPoseFrame(Pose pose, Size size, Duration time) => PoseFrame(
  landmarks: {
    for (final e in _landmarkJoints.entries)
      if (pose.landmarks[e.key] case final l?) e.value: Landmark(l.x, l.y, z: l.z, likelihood: l.likelihood),
  },
  imageSize: size,
  time: time,
);

/// Creates a camera for each coaching session. Tests replace it.
final poseCameraFactoryProvider = Provider<PoseCamera Function()>((ref) => DevicePoseCamera.new);
