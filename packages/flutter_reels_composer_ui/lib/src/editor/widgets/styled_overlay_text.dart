import 'package:flutter/material.dart';

import 'package:flutter_reels_composer_core/flutter_reels_composer_core.dart';

/// Shared text look for preview / editor / (mirror export styles).
class StyledOverlayText extends StatelessWidget {
  const StyledOverlayText({
    super.key,
    required this.layer,
    this.maxWidth,
    this.frameWidth,
  });

  final VisualLayer layer;
  final double? maxWidth;

  /// Preview width in logical pixels. Export renders text against a 390-wide
  /// design frame, so the on-screen size tracks that same ratio.
  final double? frameWidth;

  @override
  Widget build(BuildContext context) {
    final frameScale = (frameWidth ?? 390) / 390;
    final style = TextStyle(
      color: layer.color,
      fontSize: layer.fontSize * frameScale,
      fontWeight: FontWeight.w800,
      height: 1.15,
      shadows: layer.textBackdrop == TextBackdrop.stroke
          ? _strokeShadows(layer.color)
          : const [
              Shadow(
                blurRadius: 4,
                color: Colors.black87,
                offset: Offset(0, 1),
              ),
            ],
    );

    Widget child = Text(
      layer.text ?? '',
      textAlign: TextAlign.center,
      style: style,
    );

    if (layer.textBackdrop == TextBackdrop.fill) {
      child = Container(
        padding: EdgeInsets.symmetric(
          horizontal: 10 * frameScale,
          vertical: 4 * frameScale,
        ),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(8),
        ),
        child: child,
      );
    }

    if (maxWidth != null) {
      child = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth!),
        child: child,
      );
    }

    return Transform.scale(
      scale: layer.scale,
      child: Transform.rotate(angle: layer.rotation, child: child),
    );
  }

  /// Fake stroke via multi-offset shadows (export uses the same idea).
  static List<Shadow> _strokeShadows(Color fill) {
    const offsets = <Offset>[
      Offset(-1.5, -1.5),
      Offset(1.5, -1.5),
      Offset(-1.5, 1.5),
      Offset(1.5, 1.5),
      Offset(0, -1.8),
      Offset(0, 1.8),
      Offset(-1.8, 0),
      Offset(1.8, 0),
    ];
    return [
      for (final o in offsets)
        Shadow(blurRadius: 0, color: Colors.black, offset: o),
      Shadow(
        blurRadius: 2,
        color: fill.withValues(alpha: 0.2),
        offset: Offset.zero,
      ),
    ];
  }
}
