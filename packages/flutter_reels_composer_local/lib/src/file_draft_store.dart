import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:flutter_reels_composer_core/flutter_reels_composer_core.dart';

class FileDraftStore implements DraftStore {
  FileDraftStore({
    this.folderName = 'reels_composer_drafts',
    this.supportDirectory,
  });

  final Directory? supportDirectory;

  final String folderName;

  Future<Directory> _root() async {
    final base = supportDirectory ?? await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, folderName));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _projectFile(String id) async {
    final root = await _root();
    return File(p.join(root.path, id, 'project.json'));
  }

  @override
  Future<String> save(ProjectDocument project) async {
    final root = await _root();
    final dir = Directory(p.join(root.path, project.id));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    var doc = project.touch();
    final updatedClips = <TimelineClip>[];
    final retained = <String, String>{};
    for (final clip in doc.clips) {
      final path = clip.sourcePath;
      final safeId = clip.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final kept = retained[path] ??= p.equals(p.dirname(path), dir.path)
          ? path
          : await _retain(
              sourcePath: path,
              dest: File(p.join(dir.path, 'clip_$safeId${_ext(path, '.mp4')}')),
            );
      if (!await File(kept).exists()) {
        throw FileSystemException('Missing draft clip', kept);
      }
      updatedClips.add(
        kept == clip.sourcePath ? clip : clip.copyWith(sourcePath: kept),
      );
    }
    doc = doc.copyWith(clips: updatedClips);

    final musicTracks = doc.audioTracks.where((t) => t.sourcePath != null);
    for (final track in musicTracks) {
      final path = track.sourcePath!;
      final kept = await _retain(
        sourcePath: path,
        dest: File(p.join(dir.path, '${track.kind.name}${_ext(path, '.m4a')}')),
      );
      if (kept == path) continue;
      doc = doc.copyWith(
        audioTracks: doc.audioTracks
            .map((t) => t.id == track.id ? t.copyWith(sourcePath: kept) : t)
            .toList(),
      );
    }

    final parent = doc.parentVideoPath;
    if (parent != null && parent.isNotEmpty) {
      final kept = await _retain(
        sourcePath: parent,
        dest: File(p.join(dir.path, 'parent${_ext(parent, '.mp4')}')),
      );
      if (kept != parent) {
        doc = doc.copyWith(extras: {...doc.extras, 'parentVideoPath': kept});
      }
    }

    final coverPath = doc.cover.customPath;
    if (coverPath != null && coverPath.isNotEmpty) {
      final kept = await _retain(
        sourcePath: coverPath,
        dest: File(p.join(dir.path, 'cover${_ext(coverPath, '.jpg')}')),
      );
      if (kept != coverPath) {
        doc = doc.copyWith(cover: doc.cover.copyWith(customPath: kept));
      }
    }

    final file = await _projectFile(doc.id);
    final temporary = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await temporary.writeAsString(jsonEncode(doc.toJson()), flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
    return doc.id;
  }

  @override
  Future<ProjectDocument?> load(String id) async {
    final file = await _projectFile(id);
    if (!file.existsSync()) return null;
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return ProjectDocument.fromJson(json);
  }

  @override
  Future<List<ProjectDocument>> list() async {
    final root = await _root();
    final docs = <ProjectDocument>[];
    await for (final entity in root.list()) {
      if (entity is! Directory) continue;
      final file = File(p.join(entity.path, 'project.json'));
      if (!file.existsSync()) continue;
      try {
        final json =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        docs.add(ProjectDocument.fromJson(json));
      } catch (error) {
        debugPrint(
          'FileDraftStore: skipped unreadable draft ${entity.path}: $error',
        );
      }
    }
    docs.sort(
      (a, b) =>
          (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0)),
    );
    return docs;
  }

  String _ext(String path, String fallback) {
    final ext = p.extension(path);
    return ext.isEmpty ? fallback : ext;
  }

  /// Copies [sourcePath] onto [dest]. If the source is already gone, keeps a
  /// previous copy instead of rewriting the draft with a dead temp path.
  Future<String> _retain({
    required String sourcePath,
    required File dest,
  }) async {
    final source = File(sourcePath);
    if (source.path == dest.path && dest.existsSync()) return dest.path;
    if (source.existsSync()) {
      if (source.path != dest.path) {
        await source.copy(dest.path);
      }
      return dest.path;
    }
    if (dest.existsSync()) return dest.path;
    return sourcePath;
  }

  @override
  Future<void> delete(String id) async {
    final root = await _root();
    final dir = Directory(p.join(root.path, id));
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
    }
  }
}
