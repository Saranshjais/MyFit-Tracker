import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/feedback.dart';

/// Saves a video to the phone's gallery. Replaced in tests.
abstract class VideoGallery {
  /// Returns null when saved, otherwise a message for the user.
  Future<String?> save(String path);
  Future<void> share(String path, {required String text});
}

class DeviceVideoGallery implements VideoGallery {
  static const album = 'MyFit';

  @override
  Future<String?> save(String path) async {
    try {
      if (!await Gal.hasPermission(toAlbum: true) && !await Gal.requestPermission(toAlbum: true)) {
        return 'Allow MyFit Tracker to add to your gallery to save the video.';
      }
      await Gal.putVideo(path, album: album);
      return null;
    } on GalException catch (e) {
      return 'The video could not be saved: ${e.type.message}';
    }
  }

  @override
  Future<void> share(String path, {required String text}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: 'video/mp4')],
        text: text,
      ),
    );
  }
}

final videoGalleryProvider = Provider<VideoGallery>((ref) => DeviceVideoGallery());

/// Plays back a recorded form check and lets you save, share or delete it.
class FormVideoScreen extends ConsumerStatefulWidget {
  const FormVideoScreen({super.key, required this.path, required this.title});
  final String path;
  final String title;

  @override
  ConsumerState<FormVideoScreen> createState() => _FormVideoScreenState();
}

class _FormVideoScreenState extends ConsumerState<FormVideoScreen> {
  VideoPlayerController? _player;
  String? _playError;
  bool _saved = false;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    final file = File(widget.path);
    if (!file.existsSync()) {
      setState(() => _playError = 'The video file is missing.');
      return;
    }
    final player = VideoPlayerController.file(file);
    try {
      await player.initialize();
      await player.setLooping(true);
      await player.play();
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() => _player = player);
    } catch (e) {
      await player.dispose();
      if (mounted) setState(() => _playError = 'This video cannot be played here, but you can still save or share it.');
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    // A saved video lives in the gallery; the working copy can go.
    if (_saved) _deleteFile();
    super.dispose();
  }

  void _deleteFile() {
    try {
      final f = File(widget.path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  Future<void> _save() async {
    final error = await ref.read(videoGalleryProvider).save(widget.path);
    if (!mounted) return;
    if (error != null) {
      showSnack(context, error);
      return;
    }
    // Shown on the button and the line above it, so a snack bar doesn't
    // cover the Share button.
    setState(() => _saved = true);
  }

  Future<void> _share() async {
    try {
      await ref.read(videoGalleryProvider).share(widget.path, text: '${widget.title}: form check from MyFit Tracker');
    } catch (e) {
      if (mounted) showSnack(context, 'Sharing did not work: $e');
    }
  }

  Future<void> _delete() async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete this video?',
      message: _saved ? 'The copy in your gallery is kept.' : 'It has not been saved, so it will be gone.',
      confirm: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    _deleteFile();
    _gone = true;
    Navigator.of(context).pop();
  }

  Future<void> _leave() async {
    if (_saved || _gone) {
      Navigator.of(context).pop();
      return;
    }
    final discard = await showConfirmDialog(
      context,
      title: 'Leave without saving?',
      message: 'The video is not in your gallery yet. If you leave now it will be deleted.',
      confirm: 'Delete video',
      cancel: 'Stay',
      destructive: true,
    );
    if (!discard || !mounted) return;
    _deleteFile();
    _gone = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final player = _player;
    return PopScope(
      canPop: _saved || _gone,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Container(
                  color: Colors.black,
                  alignment: Alignment.center,
                  child: player != null
                      ? GestureDetector(
                          onTap: () => setState(() => player.value.isPlaying ? player.pause() : player.play()),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player)),
                              ValueListenableBuilder(
                                valueListenable: player,
                                builder: (context, v, _) => v.isPlaying
                                    ? const SizedBox.shrink()
                                    : const Icon(Icons.play_circle_fill, color: Colors.white70, size: 72),
                              ),
                            ],
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.all(24),
                          child: _playError == null
                              ? const CircularProgressIndicator()
                              : Text(
                                  _playError!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  _saved
                      ? 'Saved to your gallery, in the ${DeviceVideoGallery.album} album. Share it with your trainer or a friend.'
                      : 'This video is only on your phone. Save it to keep it, or share it.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _saved ? null : _save,
                        icon: Icon(_saved ? Icons.check : Icons.download),
                        label: Text(_saved ? 'Saved' : 'Save'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _share,
                        icon: const Icon(Icons.share),
                        label: const Text('Share'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    IconButton(
                      tooltip: 'Delete video',
                      onPressed: _delete,
                      icon: Icon(Icons.delete_outline, color: p.error),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
