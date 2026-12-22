import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_reels_composer_core/flutter_reels_composer_core.dart';
import 'package:flutter_reels_composer_local/flutter_reels_composer_local.dart';

void main() {
  test(
    'duplicate and reorder without overwriting original draft clips',
    () async {
      final dir = await Directory.systemTemp.createTemp('draft_test');
      addTearDown(() => dir.delete(recursive: true));
      final store = FileDraftStore(supportDirectory: dir);
      final clips = <TimelineClip>[];
      for (final id in ['a', 'b']) {
        final source = await File('${dir.path}/$id.mp4').writeAsString(id);
        clips.add(
          TimelineClip(
            id: id,
            sourcePath: source.path,
            sourceDuration: const Duration(seconds: 1),
          ),
        );
      }
      final id = await store.save(
        ProjectDocument.empty().copyWith(
          clips: [
            ...clips,
            clips.first.copyWith(id: 'c'),
          ],
        ),
      );
      final draft = (await store.load(id))!;
      expect(draft.clips.first.sourcePath, draft.clips.last.sourcePath);
      await store.save(draft.copyWith(clips: [draft.clips[1], draft.clips[0]]));
      final loaded = (await store.load(id))!;
      expect(
        loaded.clips.map((clip) => File(clip.sourcePath).readAsStringSync()),
        ['b', 'a'],
      );
      await expectLater(
        store.save(
          loaded.copyWith(
            clips: [
              clips.first.copyWith(
                id: 'lost',
                sourcePath: '${dir.path}/lost.mp4',
              ),
            ],
          ),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect((await store.load(id))!.clips, loaded.clips);
    },
  );
}
