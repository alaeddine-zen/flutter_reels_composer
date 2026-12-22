import '../domain/project/timeline_clip.dart';
import '../domain/project/duet_layout.dart';

class FfmpegFilters {
  const FfmpegFilters._();

  static String segment(TimelineClip clip, int width, int height) {
    final fade = clip.fadeSeconds;
    final end = clip.trimmedDuration.inMicroseconds / 1000000;
    return [
      if (clip.turns == 1) 'transpose=clock',
      if (clip.turns == 2) 'hflip,vflip',
      if (clip.turns == 3) 'transpose=cclock',
      if (clip.zoom > 1)
        'crop=trunc(iw/${clip.zoom}/2)*2:trunc(ih/${clip.zoom}/2)*2',
      coverScale(width, height),
      if (setpts(clip.speed).isNotEmpty) setpts(clip.speed),
      if (fade > 0)
        'fade=in:d=$fade,fade=out:st=${(end - fade).toStringAsFixed(6)}:d=$fade',
    ].join(',');
  }

  static String atempoChain(double speed) {
    var remaining = speed;
    if (remaining <= 0) remaining = 1;
    final parts = <String>[];
    while (remaining > 2.0 + 1e-6) {
      parts.add('atempo=2.0');
      remaining /= 2.0;
    }
    while (remaining < 0.5 - 1e-6) {
      parts.add('atempo=0.5');
      remaining /= 0.5;
    }
    if ((remaining - 1.0).abs() > 0.001) {
      parts.add('atempo=${remaining.toStringAsFixed(4)}');
    }
    return parts.join(',');
  }

  static String setpts(double speed) {
    if ((speed - 1.0).abs() < 0.001) return '';
    return 'setpts=PTS/$speed';
  }

  static String overlayEnable(Duration start, Duration end) {
    final a = (start.inMilliseconds / 1000.0).toStringAsFixed(3);
    final b = (end.inMilliseconds / 1000.0).toStringAsFixed(3);
    return "enable='between(t,$a,$b)'";
  }

  /// Center-crop to [width]×[height], matching the preview `BoxFit.cover`.
  static String coverScale(int width, int height) {
    return 'scale=$width:$height:force_original_aspect_ratio=increase,'
        'crop=$width:$height,setsar=1';
  }

  /// Flutter `ColorFilter.matrix` (row-major 4×5, offsets in 0–1) as an
  /// FFmpeg chain. Empty when the matrix is identity.
  static String colorMatrix(List<double> matrix) {
    final m = _pad20(matrix);
    const identity = <double>[
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
    var changed = false;
    for (var i = 0; i < 20; i++) {
      if ((m[i] - identity[i]).abs() > 0.0005) {
        changed = true;
        break;
      }
    }
    if (!changed) return '';

    String n(double v) => v.toStringAsFixed(4);
    final mixer =
        'format=rgba,colorchannelmixer='
        'rr=${n(m[0])}:rg=${n(m[1])}:rb=${n(m[2])}:ra=${n(m[3])}:'
        'gr=${n(m[5])}:gg=${n(m[6])}:gb=${n(m[7])}:ga=${n(m[8])}:'
        'br=${n(m[10])}:bg=${n(m[11])}:bb=${n(m[12])}:ba=${n(m[13])}:'
        'ar=${n(m[15])}:ag=${n(m[16])}:ab=${n(m[17])}:aa=${n(m[18])}';

    final ro = m[4] * 255;
    final go = m[9] * 255;
    final bo = m[14] * 255;
    if (ro.abs() < 0.05 && go.abs() < 0.05 && bo.abs() < 0.05) {
      return '$mixer,format=yuv420p';
    }
    String off(double v) {
      final text = v.abs().toStringAsFixed(2);
      return v < 0 ? 'val-$text' : 'val+$text';
    }

    return '$mixer,lutrgb=r=${off(ro)}:g=${off(go)}:b=${off(bo)},format=yuv420p';
  }

  /// Duet picture, parent on input 0 and user on input 1.
  static String duetVideoChain({
    required DuetLayout layout,
    required int width,
    required int height,
  }) {
    if (layout == DuetLayout.pip) {
      final pipW = (width * DuetGeometry.pipWidth).round().clamp(2, width);
      final pipH = (height * DuetGeometry.pipHeight).round().clamp(2, height);
      final top = (height * DuetGeometry.pipTop).round();
      final right = (width * DuetGeometry.pipRight).round();
      return '[1:v]${coverScale(width, height)}[base];'
          '[0:v]${coverScale(pipW, pipH)}[pip];'
          '[base][pip]overlay=W-w-$right:$top[v]';
    }
    final halfH = (height ~/ 2).clamp(2, height);
    final half = coverScale(width, halfH);
    return '[0:v]$half[top];'
        '[1:v]$half[bot];'
        '[top][bot]vstack=inputs=2[v]';
  }

  static String duetAudioChain() {
    final parent = DuetGeometry.parentVolume.toStringAsFixed(2);
    return '[0:a]volume=$parent[a0];[1:a]volume=1.0[a1];'
        '[a0][a1]amix=inputs=2:duration=shortest:dropout_transition=0[a]';
  }

  static bool logsIndicateMissingAudio(String logs) {
    final message = logs.toLowerCase();
    return message.contains('matches no streams') ||
        message.contains('does not contain any stream') ||
        message.contains('stream specifier') ||
        message.contains('no audio stream');
  }

  static List<double> _pad20(List<double> matrix) {
    if (matrix.length >= 20) return matrix.sublist(0, 20);
    return [...matrix, ...List<double>.filled(20 - matrix.length, 0)];
  }
}
