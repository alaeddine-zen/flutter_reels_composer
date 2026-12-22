import 'package:flutter/material.dart';
import 'package:flutter_reels_composer_core/flutter_reels_composer_core.dart';
import 'package:flutter_reels_composer_ui/src/editor/editor_page.dart';
import 'package:flutter_reels_composer_ui/src/l10n/composer_l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final language in ['fr', 'ar']) {
    testWidgets('edit and undo on a small screen ($language)', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = FakeComposerEngine();
      await engine.initialize(const EngineInitConfig());
      final labels = ComposerL10n(language);
      await tester.pumpWidget(
        MaterialApp(
          home: ComposerL10nScope(
            l10n: labels,
            child: Directionality(
              textDirection: language == 'ar'
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: EditorPage(
                config: ComposerConfig(l10n: labels),
                engine: engine,
                initialProject: ProjectDocument.fromClip(
                  clip: const TimelineClip(
                    id: 'a',
                    sourcePath: '/video',
                    sourceDuration: Duration(seconds: 5),
                  ),
                ),
                onRetake: () {},
                onCompleted: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.text('trim')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.text('copyClip')));
      await tester.pumpAndSettle();
      expect(engine.project.clips.length, 2);
      await tester.tap(find.byTooltip(labels.text('undo')));
      await tester.pumpAndSettle();
      expect(engine.project.clips.length, 1);
      await tester.tap(find.byIcon(Icons.check_circle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.text('filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.text('brightness')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Slider).last, const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(engine.project.hasAdjustments, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await engine.dispose();
    });
  }
}
