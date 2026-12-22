import 'package:equatable/equatable.dart';

class TimelineClip extends Equatable {
  const TimelineClip({
    required this.id,
    required this.sourcePath,
    required this.sourceDuration,
    this.trimStart = Duration.zero,
    Duration? trimEnd,
    this.turns = 0,
    this.zoom = 1.0,
    this.fade = false,
    this.speed = 1.0,
  }) : trimEnd = trimEnd ?? sourceDuration;

  final String id;
  final String sourcePath;
  final Duration sourceDuration;
  final Duration trimStart;
  final Duration trimEnd;
  final int turns;
  final double zoom;
  final bool fade;
  final double speed;

  double get fadeSeconds =>
      fade ? (trimmedDuration.inMicroseconds / 2000000).clamp(0.0, .35) : 0;

  double opacityAt(Duration local) {
    if (fadeSeconds == 0) return 1;
    final remaining = trimmedDuration - local;
    final edge = local < remaining ? local : remaining;
    return (edge.inMicroseconds / (fadeSeconds * 1000000)).clamp(0.0, 1.0);
  }

  Duration get trimmedDuration {
    final raw = sourceSpan;
    if (raw == Duration.zero) return Duration.zero;
    return Duration(microseconds: (raw.inMicroseconds / speed).round());
  }

  Duration get sourceSpan {
    final raw = trimEnd - trimStart;
    if (raw.isNegative) return Duration.zero;
    return raw;
  }

  /// Convert from playback time to the source timeline, preserving speed.
  List<TimelineClip>? splitAt(Duration position, String nextId) {
    const minimum = Duration(milliseconds: 100);
    if (position < minimum ||
        trimmedDuration - position < minimum ||
        nextId.isEmpty ||
        nextId == id) {
      return null;
    }
    final cut =
        trimStart +
        Duration(milliseconds: (position.inMilliseconds * speed).round());
    if (cut - trimStart < minimum || trimEnd - cut < minimum) return null;
    return [copyWith(trimEnd: cut), copyWith(id: nextId, trimStart: cut)];
  }

  TimelineClip copyWith({
    String? id,
    String? sourcePath,
    Duration? sourceDuration,
    Duration? trimStart,
    Duration? trimEnd,
    int? turns,
    double? zoom,
    bool? fade,
    double? speed,
  }) {
    return TimelineClip(
      id: id ?? this.id,
      sourcePath: sourcePath ?? this.sourcePath,
      sourceDuration: sourceDuration ?? this.sourceDuration,
      trimStart: trimStart ?? this.trimStart,
      trimEnd: trimEnd ?? this.trimEnd,
      turns: turns ?? this.turns,
      zoom: zoom ?? this.zoom,
      fade: fade ?? this.fade,
      speed: speed ?? this.speed,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'sourcePath': sourcePath,
    'sourceDurationMs': sourceDuration.inMilliseconds,
    'trimStartMs': trimStart.inMilliseconds,
    'trimEndMs': trimEnd.inMilliseconds,
    'turns': turns,
    'zoom': zoom,
    'fade': fade,
    'speed': speed,
  };

  factory TimelineClip.fromJson(Map<String, dynamic> json) {
    return TimelineClip(
      id: json['id'] as String,
      sourcePath: json['sourcePath'] as String,
      sourceDuration: Duration(milliseconds: json['sourceDurationMs'] as int),
      trimStart: Duration(milliseconds: json['trimStartMs'] as int? ?? 0),
      trimEnd: Duration(milliseconds: json['trimEndMs'] as int),
      turns: (json['turns'] as int? ?? 0) % 4,
      zoom: (json['zoom'] as num? ?? 1).toDouble().clamp(1.0, 2.0),
      fade: json['fade'] as bool? ?? false,
      speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
    );
  }

  @override
  List<Object?> get props => [
    id,
    sourcePath,
    sourceDuration,
    trimStart,
    trimEnd,
    turns,
    zoom,
    fade,
    speed,
  ];
}
