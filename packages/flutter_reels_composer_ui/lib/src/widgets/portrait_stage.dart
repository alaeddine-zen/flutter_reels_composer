import 'package:flutter/widgets.dart';

/// Centers a 9:16 stage on a black field.
///
/// The camera sensor and the phone screen are not 9:16. Export cover-crops
/// to [aspectRatio], so the preview the user frames is that same window.
class PortraitStage extends StatelessWidget {
  const PortraitStage({super.key, required this.child});

  final Widget child;

  static const double aspectRatio = 9 / 16;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF000000),
      child: Center(
        child: AspectRatio(aspectRatio: aspectRatio, child: child),
      ),
    );
  }
}
