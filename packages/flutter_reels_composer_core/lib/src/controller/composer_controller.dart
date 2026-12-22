import 'package:flutter/foundation.dart';

import '../contracts/composer_engine.dart';
import '../domain/project/project_document.dart';
import '../domain/project/project_mutation.dart';

/// Host-facing project state with a simple undo stack.
class ComposerController extends ChangeNotifier {
  ComposerController(this._engine);

  final ComposerEngine _engine;
  final List<ProjectDocument> _undo = [];
  final List<ProjectDocument> _redo = [];
  bool _gesture = false;

  ComposerEngine get engine => _engine;
  ProjectDocument get project => _engine.project;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// [coalesce] keeps a drag, a slider or a typing burst on one undo step.
  /// Call [closeGesture] when the pointer lifts so the next burst is separate.
  Future<void> apply(ProjectMutation mutation, {bool coalesce = false}) async {
    if (!(coalesce && _gesture)) {
      _undo.add(_engine.project);
      _redo.clear();
    }
    _gesture = coalesce;
    await _engine.applyMutation(mutation);
    notifyListeners();
  }

  void closeGesture() {
    _gesture = false;
  }

  Future<void> load(ProjectDocument project) async {
    _undo.clear();
    _redo.clear();
    await _engine.loadProject(project);
    notifyListeners();
  }

  Future<void> undo() async {
    _gesture = false;
    if (_undo.isEmpty) return;
    _redo.add(_engine.project);
    await _engine.loadProject(_undo.removeLast());
    notifyListeners();
  }

  Future<void> redo() async {
    _gesture = false;
    if (_redo.isEmpty) return;
    _undo.add(_engine.project);
    await _engine.loadProject(_redo.removeLast());
    notifyListeners();
  }
}
