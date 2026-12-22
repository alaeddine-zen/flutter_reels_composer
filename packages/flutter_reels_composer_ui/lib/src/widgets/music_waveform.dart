import 'package:flutter_reels_composer_core/flutter_reels_composer_core.dart';

import 'package:flutter/material.dart';

/// Measured peaks for a local audio file.
/// [progress] 0–1 highlights the played / selected start region.
class MusicWaveform extends StatefulWidget {
  const MusicWaveform({
    super.key,
    required this.seed,
    this.source,
    this.progress = 0,
    this.height = 36,
    this.accent = const Color(0xFFFF2D55),
    this.barCount = 48,
  });

  final String seed;
  final FrameExtractorPort? source;
  final double progress;
  final double height;
  final Color accent;
  final int barCount;

  @override
  State<MusicWaveform> createState() => _MusicWaveformState();
}

class _MusicWaveformState extends State<MusicWaveform> {
  List<double> _peaks = const [];
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MusicWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seed != widget.seed || oldWidget.source != widget.source) {
      _load();
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    _peaks = const [];
    final source = widget.source;
    if (source is! WaveformExtractor) return;
    try {
      final peaks = await (source as WaveformExtractor).waveform(widget.seed);
      if (mounted && request == _request) setState(() => _peaks = peaks);
    } on Exception {
      // Playback remains available when a file cannot be decoded for display.
    }
  }

  @override
  Widget build(BuildContext context) {
    final bars = _peaks.isEmpty
        ? List<double>.filled(widget.barCount, .06)
        : _peaks;
    final p = widget.progress.clamp(0.0, 1.0);
    final height = widget.height;
    final accent = widget.accent;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < bars.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 0.8),
                child: Align(
                  alignment: Alignment.center,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 80),
                    height: height * bars[i],
                    decoration: BoxDecoration(
                      color: (i / bars.length) <= p ? accent : Colors.white24,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
