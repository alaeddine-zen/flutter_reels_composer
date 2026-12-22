import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';

import 'package:flutter_reels_composer_core/flutter_reels_composer_core.dart';
import 'duet_stage.dart';
import 'styled_overlay_text.dart';

class LocalPreviewPort extends PreviewPort {
  LocalPreviewPort({
    required ProjectDocument project,
    required EffectRegistry registry,
  }) : _project = project,
       _registry = registry;

  ProjectDocument _project;
  final EffectRegistry _registry;
  VideoPlayerController? _controller;
  final AudioPlayer _voice = AudioPlayer();
  String? _voicePath;
  AudioTrack? get _voiceTrack => _project.audioTracks
      .where((t) => t.kind == AudioTrackKind.voiceover)
      .firstOrNull;
  final AudioPlayer _music = AudioPlayer();
  bool _disposed = false;
  VoidCallback? _clipListener;
  String? _loadedMusicPath;
  int _clipIndex = 0;
  bool _advancing = false;
  Future<void> _loadChain = Future<void>.value();
  int _loadGeneration = 0;
  String? _loadError;

  @override
  ProjectDocument get project => _project;

  @override
  bool get isPlaying => _controller?.value.isPlaying ?? false;

  TimelineClip? get _currentClip => _project.clips.isEmpty
      ? null
      : _project.clips[_clipIndex.clamp(0, _project.clips.length - 1)];

  Duration get _prefixDuration {
    var sum = Duration.zero;
    for (var i = 0; i < _clipIndex && i < _project.clips.length; i++) {
      sum += _project.clips[i].trimmedDuration;
    }
    return sum;
  }

  @override
  Duration get position {
    final clip = _currentClip;
    if (clip == null) return Duration.zero;
    final raw = _controller?.value.position ?? Duration.zero;
    final relative = raw - clip.trimStart;
    final local = relative.isNegative ? Duration.zero : relative;
    final timelineLocal = Duration(
      microseconds: (local.inMicroseconds / clip.speed).round(),
    );
    return _prefixDuration + timelineLocal;
  }

  @override
  Duration get duration => _project.duration;

  @override
  bool get isInitialized => _controller?.value.isInitialized ?? false;

  @override
  String? get loadError => _loadError;

  AudioTrack? get _musicTrack {
    for (final t in _project.audioTracks) {
      if (t.kind == AudioTrackKind.music) return t;
    }
    return null;
  }

  AudioTrack? get _originalTrack {
    for (final t in _project.audioTracks) {
      if (t.kind == AudioTrackKind.original) return t;
    }
    return null;
  }

  Future<void> ensureInitialized() async {
    if (_disposed || isInitialized) return;
    if (_project.clips.isEmpty) return;
    _clipIndex = 0;
    await _loadClipAt(_clipIndex, autoplay: false);
  }

  Future<void> _loadClipAt(int index, {required bool autoplay}) {
    final run = _loadChain.then((_) => _loadClipAtUnlocked(index, autoplay));
    _loadChain = run.catchError((_) {});
    return run;
  }

  Future<void> _loadClipAtUnlocked(int index, bool autoplay) async {
    if (_disposed || _project.clips.isEmpty) return;
    final generation = ++_loadGeneration;
    _loadError = null;
    VideoPlayerController? next;
    try {
      _clipIndex = index.clamp(0, _project.clips.length - 1);
      final clip = _project.clips[_clipIndex];
      next = VideoPlayerController.file(File(clip.sourcePath));
      await next.initialize();
      if (_disposed || generation != _loadGeneration) {
        await next.dispose();
        return;
      }
      await next.setLooping(false);
      await next.setPlaybackSpeed(clip.speed.clamp(0.3, 3.0));
      _loadError = null;
      await next.setVolume((_originalTrack?.volume ?? 1.0).clamp(0.0, 1.0));
      await next.seekTo(clip.trimStart);
      _attachClipListener(next);
      final previous = _controller;
      _controller = next;
      next.addListener(notifyListeners);
      next = null;
      if (previous != null) {
        previous.removeListener(notifyListeners);
        if (_clipListener != null) previous.removeListener(_clipListener!);
        await previous.dispose();
      }
      await _syncMusic(forceReload: _clipIndex == 0);
      if (autoplay && !_disposed && generation == _loadGeneration) {
        await _controller?.play();
        await _seekVoice(position);
        try {
          unawaited(_music.play().catchError((Object _) {}));
        } catch (_) {}
      }
      if (!_disposed) notifyListeners();
    } catch (error) {
      await next?.dispose();
      if (!_disposed && generation == _loadGeneration) {
        _loadError = error.toString();
        notifyListeners();
      }
    }
  }

  void _attachClipListener(VideoPlayerController controller) {
    if (_clipListener != null) {
      controller.removeListener(_clipListener!);
    }
    _clipListener = () {
      if (_disposed || _advancing) return;
      final clip = _currentClip;
      if (clip == null || !controller.value.isInitialized) return;
      final pos = controller.value.position;
      if (pos < clip.trimEnd) return;

      if (_clipIndex < _project.clips.length - 1) {
        _advancing = true;
        unawaited(() async {
          try {
            await _loadClipAt(_clipIndex + 1, autoplay: true);
          } finally {
            _advancing = false;
          }
        }());
      } else {
        // Loop whole composition from start.
        _advancing = true;
        unawaited(() async {
          try {
            await _loadClipAt(0, autoplay: controller.value.isPlaying);
            await _seekMusicTo(Duration.zero);
          } finally {
            _advancing = false;
          }
        }());
      }
    };
    controller.addListener(_clipListener!);
  }

  Future<void> _syncVoice() async {
    final track = _voiceTrack;
    final path = track?.sourcePath;
    try {
      if (path == null) {
        if (_voicePath != null) await _voice.stop();
        _voicePath = null;
        return;
      }
      if (_voicePath != path) {
        await _voice.setFilePath(path);
        if (_disposed || _voiceTrack?.sourcePath != path) return;
        _voicePath = path;
      }
      await _voice.setVolume(track!.volume);
      await _seekVoice(position);
    } catch (error) {
      debugPrint('Voice preview unavailable: $error');
    }
  }

  Future<void> _seekVoice(Duration global) async {
    if (_voicePath == null || _disposed) return;
    if (global >= (_voice.duration ?? duration)) {
      await _voice.pause();
      return;
    }
    await _voice.seek(global);
    if (isPlaying) {
      unawaited(_voice.play().catchError((Object _) {}));
    } else {
      await _voice.pause();
    }
  }

  Future<void> _syncMusic({bool forceReload = false}) async {
    if (!_disposed) await _syncVoice();
    if (_disposed) return;
    final track = _musicTrack;
    final path = track?.sourcePath;
    if (path == null || path.isEmpty || !File(path).existsSync()) {
      _loadedMusicPath = null;
      try {
        await _music.stop();
      } catch (_) {}
      return;
    }

    try {
      if (forceReload || _loadedMusicPath != path) {
        await _music.setFilePath(path);
        await _music.setLoopMode(
          track?.musicId == 'voiceover' ? LoopMode.off : LoopMode.one,
        );
        _loadedMusicPath = path;
      }
      await _music.setVolume((track?.volume ?? 1.0).clamp(0.0, 1.0));
      await _seekMusicTo(position);
      if (isPlaying) {
        unawaited(_music.play().catchError((Object _) {}));
      } else {
        await _music.pause();
      }
    } catch (_) {}
  }

  Future<void> _seekMusicTo(Duration global) async {
    try {
      final offset = _musicTrack?.startOffset ?? Duration.zero;
      await _music.seek(offset + global);
    } catch (_) {}
  }

  void updateProject(ProjectDocument project) {
    if (_disposed) return;
    final oldPaths = _project.clips.map((c) => c.sourcePath).join('|');
    final newPaths = project.clips.map((c) => c.sourcePath).join('|');
    final oldSpeeds = _project.clips.map((c) => c.speed).join('|');
    final newSpeeds = project.clips.map((c) => c.speed).join('|');
    final oldVoice = _voiceTrack;
    final oldMusic = _musicTrack?.sourcePath;
    final oldMusicVol = _musicTrack?.volume;
    final oldMusicOffset = _musicTrack?.startOffset;
    final oldOriginalVol = _originalTrack?.volume;
    final oldTimelinePos = position;
    _project = project;
    if (newPaths != oldPaths) {
      final old = _controller;
      _controller = null;
      if (old != null) {
        old.removeListener(notifyListeners);
        if (_clipListener != null) old.removeListener(_clipListener!);
        old.dispose();
      }
      _clipIndex = 0;
      ensureInitialized();
    } else {
      final c = _controller;
      if (c != null) {
        _attachClipListener(c);
        final vol = (_originalTrack?.volume ?? 1.0).clamp(0.0, 1.0);
        c.setVolume(vol);
        if (oldSpeeds != newSpeeds) {
          final clip = _currentClip;
          if (clip != null) {
            c.setPlaybackSpeed(clip.speed.clamp(0.3, 3.0));
          }
          unawaited(seek(oldTimelinePos));
        } else {
          final clip = _currentClip;
          if (clip != null && c.value.isInitialized) {
            final pos = c.value.position;
            if (pos < clip.trimStart || pos >= clip.trimEnd) {
              unawaited(c.seekTo(clip.trimStart));
            }
          }
        }
      }
      if (oldVoice != _voiceTrack) {
        if (oldVoice?.sourcePath == _voiceTrack?.sourcePath &&
            _voiceTrack != null) {
          unawaited(_voice.setVolume(_voiceTrack!.volume));
        } else {
          unawaited(_syncVoice());
        }
      }
      final musicChanged =
          oldMusic != _musicTrack?.sourcePath ||
          oldMusicVol != _musicTrack?.volume ||
          oldMusicOffset != _musicTrack?.startOffset ||
          oldOriginalVol != _originalTrack?.volume;
      if (musicChanged) {
        unawaited(_syncMusic(forceReload: oldMusic != _musicTrack?.sourcePath));
      }
      notifyListeners();
    }
  }

  /// When true, preview shows the unfiltered original (compare gesture).
  bool _compareOriginal = false;

  @override
  void setCompareOriginal(bool value) {
    if (_compareOriginal == value) return;
    _compareOriginal = value;
    notifyListeners();
  }

  List<double> _matrixForFilter() {
    if (_compareOriginal) return kIdentityColorMatrix;
    final id = _project.activeFilterId ?? 'normal';
    final desc = _registry[id];
    final base = desc is LutColorEffectDescriptor
        ? desc.matrix
        : kIdentityColorMatrix;
    return _project.colorMatrix(base);
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    await ensureInitialized();
    await _controller?.play();
    await _syncMusic();
    if (!_disposed) notifyListeners();
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    await _controller?.pause();
    await _voice.pause();
    try {
      await _music.pause();
    } catch (_) {}
    if (!_disposed) notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_disposed) return;
    await ensureInitialized();
    if (_project.clips.isEmpty) return;

    var remaining = position;
    if (remaining.isNegative) remaining = Duration.zero;
    var index = 0;
    while (index < _project.clips.length - 1 &&
        remaining > _project.clips[index].trimmedDuration) {
      remaining -= _project.clips[index].trimmedDuration;
      index++;
    }
    final clip = _project.clips[index];
    if (remaining > clip.trimmedDuration) remaining = clip.trimmedDuration;

    if (index != _clipIndex || _controller == null) {
      await _loadClipAt(index, autoplay: isPlaying);
    }
    final target =
        clip.trimStart +
        Duration(microseconds: (remaining.inMicroseconds * clip.speed).round());
    await _controller?.seekTo(target);
    await _seekMusicTo(position);
    await _seekVoice(position);
    if (!_disposed) notifyListeners();
  }

  @override
  Future<void> setLooping(bool looping) async {}

  @override
  Widget buildPreview({Key? key, bool showTextLayers = true}) {
    return _LocalPreviewView(
      key: key,
      controller: this,
      showTextLayers: showTextLayers,
    );
  }

  @override
  Future<void> disposePreview() async {
    if (_disposed) return;
    _disposed = true;
    _loadGeneration++;
    final c = _controller;
    _controller = null;
    if (c != null) {
      c.removeListener(notifyListeners);
      if (_clipListener != null) {
        c.removeListener(_clipListener!);
      }
      await c.dispose();
    }
    _clipListener = null;
    try {
      await Future.wait([_music.dispose(), _voice.dispose()]);
    } catch (_) {}
  }

  @override
  void dispose() {
    disposePreview();
    super.dispose();
  }
}

class _LocalPreviewView extends StatelessWidget {
  const _LocalPreviewView({
    super.key,
    required this.controller,
    this.showTextLayers = true,
  });

  final LocalPreviewPort controller;
  final bool showTextLayers;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (controller._loadError != null) {
          return const ColoredBox(color: Colors.black);
        }
        final vc = controller._controller;
        if (vc == null || !vc.value.isInitialized) {
          return const ColoredBox(
            color: Colors.black,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final matrix = controller._matrixForFilter();
        final pos = controller.position;
        final clip = controller._currentClip;
        Widget video = ColorFiltered(
          colorFilter: ColorFilter.matrix(previewColorMatrix(matrix)),
          child: ClipRect(
            child: Transform.scale(
              scale: clip?.zoom ?? 1,
              child: FittedBox(
                fit: BoxFit.cover,
                child: RotatedBox(
                  quarterTurns: clip?.turns ?? 0,
                  child: SizedBox(
                    width: vc.value.size.width,
                    height: vc.value.size.height,
                    child: VideoPlayer(vc),
                  ),
                ),
              ),
            ),
          ),
        );
        if (clip != null && clip.fade) {
          video = ColoredBox(
            color: Colors.black,
            child: Opacity(
              opacity: clip.opacityAt(pos - controller._prefixDuration),
              child: video,
            ),
          );
        }
        video = DuetStage(
          layout: controller.project.duetLayout,
          parentVideoPath: controller.project.parentVideoPath,
          playParent: controller.isPlaying,
          seekTo: pos,
          child: video,
        );
        return LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              fit: StackFit.expand,
              children: [
                video,
                if (showTextLayers)
                  ...controller.project.layers
                      .where(
                        (l) =>
                            l.type == VisualLayerType.text && l.visibleAt(pos),
                      )
                      .map((layer) {
                        return Align(
                          alignment: Alignment(
                            (layer.normalizedPosition.dx - 0.5) * 2,
                            (layer.normalizedPosition.dy - 0.5) * 2,
                          ),
                          child: StyledOverlayText(
                            layer: layer,
                            frameWidth: constraints.maxWidth,
                          ),
                        );
                      }),
              ],
            );
          },
        );
      },
    );
  }
}
