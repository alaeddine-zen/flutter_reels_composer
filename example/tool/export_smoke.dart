import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_reels_composer/flutter_reels_composer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp;
  final report = File('${dir.path}/result.txt');
  await report.writeAsString('running');
  try {
    final clip = TimelineClip(
      id: '1',
      sourcePath: '${dir.path}/clip.mp4',
      sourceDuration: const Duration(seconds: 2),
      turns: 1,
      zoom: 1.5,
      fade: true,
    );
    var doc = ProjectDocument.fromClip(
      clip: clip,
      settings: const VideoSettings(width: 360, height: 640),
    );
    doc = applyProjectMutation(
      doc,
      SetClipsMutation([clip, clip.copyWith(id: '2', speed: 2, turns: 0)]),
    );
    doc = applyProjectMutation(
      doc,
      SetMusicTrackMutation(sourcePath: '${dir.path}/music.m4a', volume: .3),
    );
    doc = applyProjectMutation(
      doc,
      SetVoiceoverMutation('${dir.path}/voice.m4a'),
    );
    doc = applyProjectMutation(
      doc,
      const AddTextLayerMutation(layerId: 'txt', text: 'AlloChat'),
    );
    doc = applyProjectMutation(
      doc,
      const ReplaceEffectsMutation([
        EffectInstance(
          id: 'adj',
          effectId: 'adj',
          category: 'adjustments',
          params: {'contrast': .2},
        ),
      ]),
    );
    final output = await FfmpegLgplExportPort()
        .export(doc, const ExportOptions())
        .result;
    await output.videoFile.copy('${dir.path}/out.mp4');
    await report.writeAsString(
      'success, cover: ${output.coverFile?.existsSync()}',
    );
  } catch (e, s) {
    await report.writeAsString('$e\n$s');
  }
}
