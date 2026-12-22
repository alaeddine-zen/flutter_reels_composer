import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import 'package:flutter_reels_composer_core/flutter_reels_composer_core.dart';
import '../../l10n/composer_l10n.dart';
import '../../widgets/filmstrip.dart';

class TrimToolPanel extends StatefulWidget {
  const TrimToolPanel({
    super.key,
    required this.theme,
    required this.engine,
    required this.history,
    required this.project,
    required this.preview,
    this.frameExtractor = const NoopFrameExtractor(),
    this.maxDuration = const Duration(seconds: 60),
  });

  final ComposerTheme theme;
  final ComposerEngine engine;
  final ComposerController history;
  final ProjectDocument project;
  final PreviewPort preview;
  final FrameExtractorPort frameExtractor;
  final Duration maxDuration;

  @override
  State<TrimToolPanel> createState() => _TrimToolPanelState();
}

class _TrimToolPanelState extends State<TrimToolPanel> {
  late RangeValues _range;
  int _clipIndex = 0;
  bool _scrubbing = false;

  @override
  void initState() {
    super.initState();
    _clipIndex = 0;
    _sync();
  }

  @override
  void didUpdateWidget(covariant TrimToolPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.project != widget.project && !_scrubbing) {
      if (_clipIndex >= widget.project.clips.length) {
        _clipIndex = widget.project.clips.isEmpty
            ? 0
            : widget.project.clips.length - 1;
      }
      _sync();
    }
  }

  Duration get _otherClipsDuration {
    var sum = Duration.zero;
    for (var i = 0; i < widget.project.clips.length; i++) {
      if (i == _clipIndex) continue;
      sum += widget.project.clips[i].trimmedDuration;
    }
    return sum;
  }

  double get _maxSpanMs {
    final remaining = widget.maxDuration - _otherClipsDuration;
    final clipped = remaining.isNegative ? Duration.zero : remaining;
    final clip = widget.project.clips[_clipIndex];
    final bySource = clip.sourceDuration.inMilliseconds.toDouble();
    return (clipped.inMilliseconds * clip.speed)
        .clamp(1.0, bySource)
        .toDouble();
  }

  Duration _prefixBeforeClip(ProjectDocument project, int index) {
    var sum = Duration.zero;
    for (var i = 0; i < index && i < project.clips.length; i++) {
      sum += project.clips[i].trimmedDuration;
    }
    return sum;
  }

  void _sync() {
    if (widget.project.clips.isEmpty) {
      _range = const RangeValues(0, 1);
      return;
    }
    final clip = widget.project.clips[_clipIndex];
    final total = clip.sourceDuration.inMilliseconds
        .toDouble()
        .clamp(1.0, double.infinity)
        .toDouble();
    var start = clip.trimStart.inMilliseconds.toDouble().clamp(0.0, total);
    var end = clip.trimEnd.inMilliseconds.toDouble().clamp(0.0, total);
    final maxSpan = _maxSpanMs;
    if (end - start > maxSpan) {
      end = start + maxSpan;
      if (end > total) {
        end = total;
        start = (end - maxSpan).clamp(0.0, total);
      }
    }
    _range = RangeValues(start, end);
  }

  Future<void> _commit(
    RangeValues v, {
    required bool previewStart,
    bool coalesce = false,
  }) async {
    final clip = widget.project.clips[_clipIndex];
    await widget.history.apply(
      UpdateClipTrimMutation(
        clipId: clip.id,
        trimStart: Duration(milliseconds: v.start.round()),
        trimEnd: Duration(milliseconds: v.end.round()),
      ),
      coalesce: coalesce,
    );
    final project = widget.engine.project;
    final prefix = _prefixBeforeClip(project, _clipIndex);
    final span = Duration(
      milliseconds: ((v.end - v.start) / clip.speed).round(),
    );
    final global = previewStart ? prefix : prefix + span;
    await widget.preview.pause();
    await widget.preview.seek(global);
  }

  Future<void> _onChanged(RangeValues v) async {
    var start = v.start;
    var end = v.end;
    final maxSpan = _maxSpanMs;
    if (end - start > maxSpan) {
      if ((v.start - _range.start).abs() > (v.end - _range.end).abs()) {
        start = end - maxSpan;
      } else {
        end = start + maxSpan;
      }
    }
    final next = RangeValues(start, end);
    final movedStart =
        (next.start - _range.start).abs() >= (next.end - _range.end).abs();
    setState(() {
      _scrubbing = true;
      _range = next;
    });
    await _commit(next, previewStart: movedStart, coalesce: true);
  }

  Future<void> _onChangeEnd(RangeValues v) async {
    HapticFeedback.selectionClick();
    await _commit(v, previewStart: true, coalesce: true);
    widget.history.closeGesture();
    if (!mounted) return;
    setState(() => _scrubbing = false);
    // Resume from trim start so user sees the kept segment.
    unawaited(widget.preview.play());
  }

  Future<void> _replace(List<TimelineClip> next, int selected) async {
    await widget.preview.pause();
    if (!mounted) return;
    await widget.history.apply(SetClipsMutation(next));
    if (!mounted) return;
    setState(() {
      _clipIndex = selected;
    });
    await widget.preview.seek(
      _prefixBeforeClip(widget.engine.project, selected) +
          const Duration(milliseconds: 1),
    );
  }

  Widget _clipActions(List<TimelineClip> clips, TimelineClip clip) {
    final index = _clipIndex;
    final position =
        widget.preview.position - _prefixBeforeClip(widget.project, index);
    final parts = clip.splitAt(position, const Uuid().v4());
    final canCopy =
        widget.project.duration + clip.trimmedDuration <= widget.maxDuration;
    Widget action(String key, IconData icon, VoidCallback? callback) =>
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white38,
          ),
          onPressed: callback,
          icon: Icon(icon, size: 18),
          label: Text(context.composerL10n.text(key)),
        );
    void transform(TimelineClip updated) {
      widget.history.apply(SetClipsMutation([...clips]..[index] = updated));
    }

    void move(int target) {
      final next = [...clips]..removeAt(index);
      next.insert(target, clip);
      _replace(next, target);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          action(
            'splitClip',
            Icons.content_cut,
            parts == null
                ? null
                : () => _replace(
                    [...clips]..replaceRange(index, index + 1, parts),
                    index + 1,
                  ),
          ),
          action(
            'copyClip',
            Icons.copy,
            canCopy
                ? () => _replace(
                    [...clips]
                      ..insert(index + 1, clip.copyWith(id: const Uuid().v4())),
                    index + 1,
                  )
                : null,
          ),
          action(
            'rotateClip',
            Icons.rotate_right,
            () => transform(clip.copyWith(turns: (clip.turns + 1) % 4)),
          ),
          TextButton.icon(
            onPressed: () => transform(
              clip.copyWith(zoom: clip.zoom >= 2 ? 1 : clip.zoom + .25),
            ),
            icon: const Icon(Icons.crop, color: Colors.white),
            label: Text(
              '${context.composerL10n.text('cropClip')} ${clip.zoom}×',
              style: const TextStyle(color: Colors.white),
            ),
          ),
          action(
            'fadeClip',
            clip.fade ? Icons.check_circle : Icons.gradient,
            () => transform(clip.copyWith(fade: !clip.fade)),
          ),
          action(
            'earlier',
            Icons.arrow_back,
            index > 0 ? () => move(index - 1) : null,
          ),
          action(
            'later',
            Icons.arrow_forward,
            index + 1 < clips.length ? () => move(index + 1) : null,
          ),
          action(
            'removeClip',
            Icons.delete_outline,
            clips.length > 1
                ? () => _replace(
                    [...clips]..removeAt(index),
                    index.clamp(0, clips.length - 2),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.project.clips.isEmpty) {
      return const SizedBox.shrink();
    }
    final clips = widget.project.clips;
    final clip = clips[_clipIndex];
    final total = clip.sourceDuration.inMilliseconds
        .toDouble()
        .clamp(1.0, double.infinity)
        .toDouble();
    final maxSpan = _maxSpanMs;
    final kept = Duration(milliseconds: (_range.end - _range.start).round());

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _clipActions(clips, clip),
          Slider(
            activeColor: widget.theme.accent,
            value:
                (widget.preview.position -
                        _prefixBeforeClip(widget.project, _clipIndex))
                    .inMilliseconds
                    .toDouble()
                    .clamp(0.0, clip.trimmedDuration.inMilliseconds.toDouble()),
            max: clip.trimmedDuration.inMilliseconds.toDouble().clamp(
              1.0,
              double.infinity,
            ),
            onChangeStart: (_) => widget.preview.pause(),
            onChanged: (v) => widget.preview.seek(
              _prefixBeforeClip(widget.project, _clipIndex) +
                  Duration(milliseconds: v.round()),
            ),
          ),
          if (clips.length > 1)
            Row(
              children: [
                IconButton(
                  onPressed: _clipIndex > 0
                      ? () => setState(() {
                          _clipIndex--;
                          _sync();
                        })
                      : null,
                  icon: const Icon(Icons.chevron_left, color: Colors.white),
                ),
                Expanded(
                  child: Text(
                    'Clip ${_clipIndex + 1}/${clips.length}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: widget.theme.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _clipIndex < clips.length - 1
                      ? () => setState(() {
                          _clipIndex++;
                          _sync();
                        })
                      : null,
                  icon: const Icon(Icons.chevron_right, color: Colors.white),
                ),
              ],
            ),
          Text(
            '${_fmt(Duration(milliseconds: _range.start.round()))} → '
            '${_fmt(Duration(milliseconds: _range.end.round()))}'
            '  · ${_fmt(kept)} ${context.composerL10n.text('kept')}'
            '  · max ${_fmt(Duration(milliseconds: maxSpan.round()))}',
            textAlign: TextAlign.center,
            style: TextStyle(color: widget.theme.muted, fontSize: 12),
          ),
          const SizedBox(height: 6),
          Filmstrip(
            sourcePath: clip.sourcePath,
            frameExtractor: widget.frameExtractor,
            start: Duration.zero,
            end: clip.sourceDuration,
            height: 56,
            count: 10,
            accent: widget.theme.accent,
            range: RangeValues(
              (_range.start / total).clamp(0.0, 1.0),
              (_range.end / total).clamp(0.0, 1.0),
            ),
          ),
          RangeSlider(
            values: _range,
            min: 0,
            max: total,
            activeColor: widget.theme.accent,
            inactiveColor: Colors.white24,
            onChangeStart: (_) => widget.history.closeGesture(),
            onChanged: (v) => unawaited(_onChanged(v)),
            onChangeEnd: (v) => unawaited(_onChangeEnd(v)),
          ),
        ],
      ),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
