enum DuetLayout { none, split, pip }

/// Shared duet frame so the preview and the export use the same box.
class DuetGeometry {
  const DuetGeometry._();

  static const pipWidth = 360 / 1080;
  static const pipHeight = 640 / 1920;
  static const pipTop = 72 / 1920;
  static const pipRight = 24 / 1080;

  /// Parent loudness while the user track stays at 1. Matches the preview.
  static const parentVolume = 0.35;
}

extension DuetLayoutX on DuetLayout {
  bool get isActive => this != DuetLayout.none;

  static DuetLayout parse(String? raw) {
    if (raw == null || raw.isEmpty) return DuetLayout.none;
    return DuetLayout.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => DuetLayout.none,
    );
  }
}
