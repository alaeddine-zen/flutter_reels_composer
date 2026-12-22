import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flutter_reels_composer_core/flutter_reels_composer_core.dart';
import '../../l10n/composer_l10n.dart';

class FilterToolPanel extends StatefulWidget {
  const FilterToolPanel({
    super.key,
    required this.theme,
    required this.engine,
    required this.history,
    required this.selectedId,
    required this.intensity,
    this.frameExtractor = const NoopFrameExtractor(),
    this.previewSourcePath,
    this.filterHistory,
    this.thumbnailAt = Duration.zero,
    this.onCompareChanged,
  });

  final ComposerTheme theme;
  final ComposerEngine engine;
  final ComposerController history;
  final String? selectedId;
  final double intensity;
  final FrameExtractorPort frameExtractor;
  final String? previewSourcePath;
  final FilterHistory? filterHistory;
  final Duration thumbnailAt;
  final ValueChanged<bool>? onCompareChanged;

  @override
  State<FilterToolPanel> createState() => _FilterToolPanelState();
}

class _FilterToolPanelState extends State<FilterToolPanel> {
  late final FilterHistory _library = widget.filterHistory ?? FilterHistory();
  late double _intensity;
  File? _thumb;
  int _request = 0;
  String _control = 'intensity';
  String _group = 'allFilters';
  static const _groups = {
    'portraits': {'pearl', 'blush', 'honey', 'soft', 'linen', 'warm', 'sand'},
    'outdoors': {
      'forest',
      'glacier',
      'lagoon',
      'vivid',
      'sunset',
      'cool',
      'pop',
      'mist',
    },
    'cinematic': {
      'cinema',
      'night',
      'fade',
      'cobalt',
      'dusk',
      'bronze',
      'retro',
      'clay',
    },
    'monochrome': {
      'mono',
      'polar',
      'graphite',
      'silver',
      'sepia',
      'ink',
      'paper',
    },
  };

  Future<void> _adjust(double value, {bool reset = false}) {
    final project = widget.engine.project;
    final values = {
      for (final key in ProjectDocument.adjustmentKeys)
        key: key == _control ? value : project.adjustment(key),
    };
    return widget.history.apply(
      ReplaceEffectsMutation([
        ...project.effects.where((e) => e.category != 'adjustments'),
        if (!reset && values.values.any((v) => v != 0))
          EffectInstance(
            id: 'adjustments',
            effectId: 'adjustments',
            category: 'adjustments',
            params: values,
          ),
      ]),
      coalesce: !reset,
    );
  }

  @override
  void initState() {
    super.initState();
    _intensity = widget.intensity.clamp(0.0, 1.0);
    _loadThumb();
  }

  @override
  void didUpdateWidget(covariant FilterToolPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.intensity != widget.intensity) {
      _intensity = widget.intensity.clamp(0.0, 1.0);
    }
    if (oldWidget.previewSourcePath != widget.previewSourcePath ||
        oldWidget.thumbnailAt != widget.thumbnailAt) {
      _loadThumb();
    }
  }

  Future<void> _loadThumb() async {
    final request = ++_request;
    _thumb = null;
    final path = widget.previewSourcePath;
    if (path == null || path.isEmpty) {
      setState(() => _thumb = null);
      return;
    }
    final f = await widget.frameExtractor.extractOne(
      sourcePath: path,
      height: 128,
      at: widget.thumbnailAt,
    );
    if (!mounted || request != _request) return;
    setState(() => _thumb = f);
  }

  Future<void> _applyFilter(String id) async {
    HapticFeedback.selectionClick();
    _library.select(id);
    await widget.history.apply(
      SetColorFilterMutation(id, intensity: _intensity),
    );
  }

  Future<void> _applyIntensity(double v) async {
    setState(() => _intensity = v);
    final id = widget.selectedId ?? 'normal';
    await widget.history.apply(
      SetColorFilterMutation(id, intensity: v),
      coalesce: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strength = _control == 'intensity';
    final value = strength
        ? _intensity
        : widget.engine.project.adjustment(_control);
    final all = widget.engine.effectRegistry.colorFilters;
    final categories = {
      if (_library.favorites.isNotEmpty) 'favoriteFilters': _library.favorites,
      if (_library.recent.isNotEmpty) 'recentFilters': _library.recent.toSet(),
      ..._groups,
    };
    final group = categories[_group];
    final filters = all
        .where((e) => group == null || e.id == 'normal' || group.contains(e.id))
        .toList();
    if (_group == 'recentFilters') {
      filters.sort(
        (a, b) => _library.recent
            .indexOf(a.id)
            .compareTo(_library.recent.indexOf(b.id)),
      );
    }
    if (filters.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          context.composerL10n.text('noFilter'),
          style: const TextStyle(color: Colors.white54),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (widget.selectedId != null && widget.selectedId != 'normal')
                IconButton(
                  tooltip: context.composerL10n.text('favoriteFilters'),
                  icon: Icon(
                    _library.favorites.contains(widget.selectedId)
                        ? Icons.star
                        : Icons.star_border,
                    color: Colors.amber,
                  ),
                  onPressed: () => setState(() {
                    _library.toggle(widget.selectedId!);
                    if (_group == 'favoriteFilters' &&
                        _library.favorites.isEmpty)
                      _group = 'allFilters';
                  }),
                ),
              for (final category in ['allFilters', ...categories.keys])
                if (category == 'allFilters' ||
                    all.any((e) => categories[category]!.contains(e.id)))
                  TextButton(
                    onPressed: () => setState(() => _group = category),
                    child: Text(
                      context.composerL10n.text(category),
                      style: TextStyle(
                        color: _group == category
                            ? widget.theme.accent
                            : Colors.white70,
                      ),
                    ),
                  ),
            ],
          ),
        ),
        SizedBox(
          height: 96,
          child: ListView.separated(
            key: ValueKey(_group),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: filters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final f = filters[index];
              final selected = f.id == (widget.selectedId ?? 'normal');
              final matrix = widget.engine.project.colorMatrix(
                f.matrix,
                intensity: _intensity,
              );
              return GestureDetector(
                onTap: () => _applyFilter(f.id),
                onLongPress: f.id == 'normal'
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _library.toggle(f.id);
                          if (_group == 'favoriteFilters' &&
                              _library.favorites.isEmpty)
                            _group = 'allFilters';
                        });
                      },
                child: Column(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? widget.theme.accent
                              : Colors.white24,
                          width: selected ? 2.5 : 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: ColorFiltered(
                        colorFilter: ColorFilter.matrix(
                          previewColorMatrix(matrix),
                        ),
                        child: _thumb != null
                            ? Image.file(_thumb!, fit: BoxFit.cover)
                            : Container(
                                color: const Color(0xFF667788),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.landscape,
                                  color: Colors.white70,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      (_library.favorites.contains(f.id) ? '★ ' : '') +
                          context.composerL10n.filterName(f.id, f.name),
                      style: TextStyle(
                        color: selected
                            ? widget.theme.accent
                            : widget.theme.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final key in [
                'intensity',
                ...ProjectDocument.adjustmentKeys,
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: ChoiceChip(
                    showCheckmark: false,
                    selectedColor: widget.theme.accent,
                    backgroundColor: Colors.white12,
                    labelStyle: const TextStyle(color: Colors.white),
                    label: Text(context.composerL10n.text(key)),
                    selected: key == _control,
                    onSelected: (_) => setState(() => _control = key),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.restart_alt, color: Colors.white),
                tooltip: context.composerL10n.text('resetAdjustments'),
                onPressed: () async {
                  widget.history.closeGesture();
                  if (strength) {
                    await _applyIntensity(1);
                    widget.history.closeGesture();
                  } else {
                    await _adjust(0, reset: true);
                  }
                },
              ),
              Expanded(
                child: Slider(
                  min: strength ? 0 : -1,
                  value: value,
                  onChangeStart: (_) => widget.history.closeGesture(),
                  onChanged: (v) => strength ? _applyIntensity(v) : _adjust(v),
                  onChangeEnd: (_) => widget.history.closeGesture(),
                  activeColor: widget.theme.accent,
                  inactiveColor: Colors.white24,
                ),
              ),
              SizedBox(
                width: 46,
                child: Text(
                  '${(value * 100).round()}%',
                  textAlign: TextAlign.end,
                  style: TextStyle(color: widget.theme.muted, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Listener(
              onPointerDown: (_) => widget.onCompareChanged?.call(true),
              onPointerUp: (_) => widget.onCompareChanged?.call(false),
              onPointerCancel: (_) => widget.onCompareChanged?.call(false),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white12,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.compare, color: Colors.white70, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      context.composerL10n.text('compareOriginal'),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
