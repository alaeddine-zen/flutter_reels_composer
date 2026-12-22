import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_reels_composer_core/flutter_reels_composer_core.dart';

void main() {
  test('voiceover survives music changes and can be removed separately', () {
    var project = applyProjectMutation(
      ProjectDocument.empty(),
      const SetVoiceoverMutation('v.m4a', volume: .6),
    );
    expect(const ExportPlanner().plan(project).needsMusic, isTrue);
    project = applyProjectMutation(
      project,
      const SetMusicTrackMutation(sourcePath: 'm.m4a'),
    );
    project = ProjectDocument.fromJson(project.toJson());
    expect(project.audioTracks.length, 2);
    expect(project.audioTracks.first.volume, .6);
    project = applyProjectMutation(project, const SetVoiceoverMutation(null));
    expect(project.audioTracks.single.sourcePath, 'm.m4a');
  });
  test('filter history deduplicates, caps recents, and supports removal', () {
    final history = FilterHistory();
    for (var i = 0; i < 10; i++) {
      history.select('f$i');
    }
    history
      ..select('f4')
      ..select('normal')
      ..toggle('f4');
    expect(history.recent.first, 'f4');
    expect(history.recent.toSet().length, 8);
    expect(history.favorites, {'f4'});
    history.toggle('f4');
    expect(history.favorites, isEmpty);
  });
  test('clip transforms survive drafts and respect playback speed', () {
    const source = TimelineClip(
      id: 'c',
      sourcePath: 'x',
      sourceDuration: Duration(seconds: 4),
      speed: 2,
    );
    final clip = source.copyWith(turns: 1, zoom: 1.5, fade: true);
    expect(TimelineClip.fromJson(clip.toJson()), clip);
    final old = clip.toJson()
      ..remove('turns')
      ..remove('zoom')
      ..remove('fade');
    expect(TimelineClip.fromJson(old), source);
    expect(
      clip.opacityAt(const Duration(milliseconds: 175)),
      closeTo(.5, .001),
    );
    expect(
      clip.opacityAt(const Duration(milliseconds: 1825)),
      closeTo(.5, .001),
    );
    final graph = FfmpegFilters.segment(clip, 360, 640);
    expect(graph, contains('transpose=clock,crop='));
    expect(graph, contains('fade=out:st=1.650000'));
  });
  test('waveform uses peak magnitude around unsigned silence', () {
    expect(waveformPeaks([128, 128, 64, 0], count: 2), [0.0, 1.0]);
    expect(waveformPeaks([]), isEmpty);
  });
  group('ProjectDocument + mutations', () {
    test('fromClip seeds original audio and normal filter', () {
      final project = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 10),
        ),
      );
      expect(project.schemaVersion, kProjectSchemaVersion);
      expect(project.clips, hasLength(1));
      expect(
        project.audioTracks.any((t) => t.kind == AudioTrackKind.original),
        isTrue,
      );
      expect(project.activeFilterId, 'normal');
    });

    test('trim mutation updates clip bounds', () {
      var project = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 10),
        ),
      );
      project = applyProjectMutation(
        project,
        const UpdateClipTrimMutation(
          clipId: 'c1',
          trimStart: Duration(seconds: 1),
          trimEnd: Duration(seconds: 4),
        ),
      );
      expect(project.clips.first.trimStart, const Duration(seconds: 1));
      expect(project.clips.first.trimmedDuration, const Duration(seconds: 3));
    });

    test('color filter intensity is stored', () {
      var project = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 5),
        ),
      );
      project = applyProjectMutation(
        project,
        const SetColorFilterMutation('warm', intensity: 0.4),
      );
      expect(project.activeFilterId, 'warm');
      expect(project.activeFilterIntensity, closeTo(0.4, 0.001));
    });

    test('schema v1 json migrates to v2', () {
      final json = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 2),
        ),
      ).toJson();
      json.remove('schemaVersion');
      final restored = ProjectDocument.fromJson(json);
      expect(restored.schemaVersion, kProjectSchemaVersion);
    });
  });

  test('split respects speed, trim, duration and clip IDs', () {
    const clip = TimelineClip(
      id: 'a',
      sourcePath: 'x',
      speed: 2,
      trimStart: Duration(seconds: 1),
      sourceDuration: Duration(seconds: 7),
    );
    expect(clip.splitAt(Duration.zero, 'b'), isNull);
    final parts = clip.splitAt(const Duration(seconds: 1), 'b')!;
    expect(parts.first.trimEnd, const Duration(seconds: 3));
    expect(parts.last.trimStart, parts.first.trimEnd);
    expect(parts.last.id, 'b');
    expect(
      parts.first.trimmedDuration + parts.last.trimmedDuration,
      clip.trimmedDuration,
    );
  });

  test(
    'manual adjustments survive drafts and trigger export without preset',
    () {
      final project =
          ProjectDocument.fromClip(
            clip: const TimelineClip(
              id: 'a',
              sourcePath: 'a',
              sourceDuration: Duration(seconds: 2),
            ),
          ).copyWith(
            effects: const [
              EffectInstance(
                id: 'adjustments',
                effectId: 'adjustments',
                category: 'adjustments',
                params: {'brightness': .5},
              ),
            ],
          );
      final saved = ProjectDocument.fromJson(project.toJson());
      expect(saved.colorMatrix(kIdentityColorMatrix)[4], closeTo(.09, .001));
      expect(const ExportPlanner().plan(saved).needsFilter, isTrue);
    },
  );

  group('ExportPlanner', () {
    test('preserves low intensities and scales normalized offsets once', () {
      final source = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'a',
          sourcePath: 'a.mp4',
          sourceDuration: Duration(seconds: 1),
        ),
      );
      for (final value in [0.0, .01, .05, .06, 1.0]) {
        final project = applyProjectMutation(
          source,
          SetColorFilterMutation('warm', intensity: value),
        );
        expect(const ExportPlanner().plan(project).needsFilter, value > 0);
      }
      final m = List<double>.of(kIdentityColorMatrix)..[4] = .1;
      expect(previewColorMatrix(m)[4], 25.5);
      expect(m[4], .1);
    });
    test('trim-only does not need reencode', () {
      final project = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 5),
        ),
      );
      final plan = const ExportPlanner().plan(project);
      expect(plan.needsReencode, isFalse);
    });

    test('text overlay needs reencode', () {
      var project = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 5),
        ),
      );
      project = applyProjectMutation(
        project,
        const AddTextLayerMutation(layerId: 't1', text: 'Hello'),
      );
      expect(const ExportPlanner().plan(project).needsText, isTrue);
      expect(const ExportPlanner().plan(project).needsReencode, isTrue);
    });

    test('music track needs reencode', () {
      var project = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 5),
        ),
      );
      project = applyProjectMutation(
        project,
        const SetMusicTrackMutation(musicId: 'm1', sourcePath: '/tmp/song.m4a'),
      );
      final plan = const ExportPlanner().plan(project);
      expect(plan.needsMusic, isTrue);
      expect(plan.needsReencode, isTrue);
    });

    test('multi-clip concat needs reencode', () {
      final project = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 5),
        ),
      );
      final two = project.copyWith(
        clips: [
          ...project.clips,
          const TimelineClip(
            id: 'c2',
            sourcePath: '/tmp/b.mp4',
            sourceDuration: Duration(seconds: 4),
          ),
        ],
      );
      final plan = const ExportPlanner().plan(two);
      expect(plan.needsConcat, isTrue);
      expect(plan.needsReencode, isTrue);
    });

    test('lowering original volume needs reencode', () {
      var project = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 5),
        ),
      );
      project = applyProjectMutation(
        project,
        const SetMusicTrackMutation(originalVolume: 0),
      );
      final plan = const ExportPlanner().plan(project);
      expect(plan.needsVolume, isTrue);
      expect(plan.needsMusic, isFalse);
      expect(plan.needsReencode, isTrue);
    });

    test('speed change needs reencode', () {
      var project = ProjectDocument.fromClip(
        clip: const TimelineClip(
          id: 'c1',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: Duration(seconds: 5),
        ),
      );
      project = applyProjectMutation(
        project,
        const UpdateClipSpeedMutation(clipId: 'c1', speed: 2.0),
      );
      final plan = const ExportPlanner().plan(project);
      expect(plan.needsSpeed, isTrue);
      expect(plan.needsReencode, isTrue);
    });
  });

  group('FfmpegFilters color matrix', () {
    test('identity matrix exports nothing', () {
      expect(FfmpegFilters.colorMatrix(kIdentityColorMatrix), isEmpty);
    });

    test('warm matrix keeps the channel mix and the offset', () {
      const warm = <double>[
        1.1,
        0,
        0,
        0,
        0.02,
        0,
        1.0,
        0,
        0,
        0,
        0,
        0,
        0.9,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ];
      final chain = FfmpegFilters.colorMatrix(matrixWithIntensity(warm, 1));
      expect(chain, contains('colorchannelmixer='));
      expect(chain, contains('rr=1.1000'));
      expect(chain, contains('bb=0.9000'));
      expect(chain, contains('lutrgb=r=val+5.10'));
    });

    test('partial intensity lerps toward identity before export', () {
      const mono = <double>[
        0.33,
        0.33,
        0.33,
        0,
        0,
        0.33,
        0.33,
        0.33,
        0,
        0,
        0.33,
        0.33,
        0.33,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ];
      final half = FfmpegFilters.colorMatrix(matrixWithIntensity(mono, 0.5));
      expect(half, contains('rr=0.6650'));
    });

    test('cover scale crops instead of padding', () {
      expect(
        FfmpegFilters.coverScale(1080, 1920),
        'scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1',
      );
    });

    test('missing-audio logs are distinguished from other ffmpeg failures', () {
      expect(
        FfmpegFilters.logsIndicateMissingAudio(
          'Stream specifier :a matches no streams',
        ),
        isTrue,
      );
      expect(
        FfmpegFilters.logsIndicateMissingAudio('Invalid data found'),
        isFalse,
      );
    });
  });

  group('EditorToolRegistry', () {
    test('hides tools the gate does not allow', () {
      final registry = EditorToolRegistry(
        builtins: const [
          _StubTool('trim', ComposerFeature.trim),
          _StubTool('stickers', ComposerFeature.stickers),
        ],
      );
      final gate = CapabilityGate.resolve(
        engine: ComposerCapabilities.localV1,
        enabledFeatures: kDefaultV1Features,
      );
      final visible = registry.visible(gate);
      expect(visible.map((t) => t.id), ['trim']);
    });

    test('host tools are visible without changing the local engine', () {
      final registry = EditorToolRegistry(
        builtins: const [],
        extras: const [_StubTool('host-stickers', ComposerFeature.stickers)],
      );
      final gate = CapabilityGate.resolve(
        engine: ComposerCapabilities.localV1,
        enabledFeatures: kDefaultV1Features,
      );
      expect(registry.visible(gate).single.id, 'host-stickers');
    });

    test('host tool replaces a built-in with the same id', () {
      final registry = EditorToolRegistry(
        builtins: const [_StubTool('trim', ComposerFeature.trim)],
        extras: const [_StubTool('trim', ComposerFeature.colorFilters)],
      );
      expect(registry.all, hasLength(1));
      expect(registry.byId('trim')?.feature, ComposerFeature.colorFilters);
    });
  });

  group('TemplateCatalog', () {
    test('bundled ids are stable for host overrides', () {
      const ids = [
        'intro_trend',
        'punchline',
        'recap_3',
        'slow_mo',
        'quote',
        'duet_ready',
      ];
      expect(TemplateCatalog.bundled.templates.map((t) => t.id), ids);
      expect(
        TemplateCatalog.bundled.byId('duet_ready')?.duetLayout,
        DuetLayout.split,
      );
    });
  });

  group('ComposerController undo', () {
    test('undo restores previous project', () async {
      final engine = FakeComposerEngine();
      await engine.initialize(const EngineInitConfig());
      final controller = ComposerController(engine);
      await controller.load(
        ProjectDocument.fromClip(
          clip: const TimelineClip(
            id: 'c1',
            sourcePath: '/tmp/a.mp4',
            sourceDuration: Duration(seconds: 5),
          ),
        ),
      );
      await controller.apply(const SetColorFilterMutation('warm'));
      expect(controller.project.activeFilterId, 'warm');
      await controller.undo();
      expect(controller.project.activeFilterId, 'normal');
      await engine.dispose();
    });

    test('a slider burst is a single undo step', () async {
      final engine = FakeComposerEngine();
      await engine.initialize(const EngineInitConfig());
      final controller = ComposerController(engine);
      await controller.load(
        ProjectDocument.fromClip(
          clip: const TimelineClip(
            id: 'c1',
            sourcePath: '/tmp/a.mp4',
            sourceDuration: Duration(seconds: 5),
          ),
        ),
      );
      await controller.apply(
        const SetColorFilterMutation('warm', intensity: 0.2),
        coalesce: true,
      );
      await controller.apply(
        const SetColorFilterMutation('warm', intensity: 0.8),
        coalesce: true,
      );
      expect(controller.project.activeFilterIntensity, 0.8);
      await controller.undo();
      expect(controller.project.activeFilterId, 'normal');
      expect(controller.canUndo, isFalse);
      await engine.dispose();
    });

    test('closeGesture starts a new undo step', () async {
      final engine = FakeComposerEngine();
      await engine.initialize(const EngineInitConfig());
      final controller = ComposerController(engine);
      await controller.load(
        ProjectDocument.fromClip(
          clip: const TimelineClip(
            id: 'c1',
            sourcePath: '/tmp/a.mp4',
            sourceDuration: Duration(seconds: 5),
          ),
        ),
      );
      await controller.apply(
        const SetColorFilterMutation('warm'),
        coalesce: true,
      );
      controller.closeGesture();
      await controller.apply(
        const SetColorFilterMutation('cool'),
        coalesce: true,
      );
      await controller.undo();
      expect(controller.project.activeFilterId, 'warm');
      await controller.undo();
      expect(controller.project.activeFilterId, 'normal');
      await engine.dispose();
    });

    test('initialMusic is the requested catalog track', () {
      const track = MusicTrack(
        id: 'sound:1',
        title: 'Sound',
        artist: 'Someone',
        sourcePath: '/tmp/sound.m4a',
      );
      ComposerConfig config(String? id) => ComposerConfig(
        musicCatalog: const MusicCatalog(tracks: [track]),
        initialMusicId: id,
      );
      expect(config('sound:1').initialMusic, track);
      expect(config('other').initialMusic, isNull);
      expect(config(null).initialMusic, isNull);
    });
  });
}

class _StubTool implements EditorTool {
  const _StubTool(this.id, this.feature);

  @override
  final String id;
  @override
  final ComposerFeature feature;

  @override
  IconData icon(BuildContext context) => Icons.extension;

  @override
  String label(ComposerToolL10n l10n) => id;

  @override
  Widget buildPanel(EditorToolContext context) => const SizedBox.shrink();
}
