import 'dart:io';

import 'package:video_player/video_player.dart';

/// File duration when the container reports one. Gallery metadata is often
/// truncated to whole seconds, and a recording stop time is a wall clock.
Future<Duration?> probeVideoDuration(String path) async {
  final file = File(path);
  if (!file.existsSync() || file.lengthSync() == 0) return null;
  final controller = VideoPlayerController.file(file);
  try {
    await controller.initialize();
    final duration = controller.value.duration;
    if (duration > Duration.zero) return duration;
  } catch (_) {
    return null;
  } finally {
    await controller.dispose();
  }
  return null;
}
