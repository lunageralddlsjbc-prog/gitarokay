
class Transposer {
  static const _chromatic = [
    'C', 'C#', 'D', 'D#', 'E', 'F',
    'F#', 'G', 'G#', 'A', 'A#', 'B',
  ];

  static const _flatToSharp = {
    'Db': 'C#',
    'Eb': 'D#',
    'Gb': 'F#',
    'Ab': 'G#',
    'Bb': 'A#',
  };

  static const _sharpToFlat = {
    'C#': 'Db',
    'D#': 'Eb',
    'F#': 'Gb',
    'G#': 'Ab',
    'A#': 'Bb',
  };

  static const _allRoots = [
    'C#', 'D#', 'F#', 'G#', 'A#',
    'Db', 'Eb', 'Gb', 'Ab', 'Bb',
    'C', 'D', 'E', 'F', 'G', 'A', 'B',
  ];

  static String transposeChord(String chord, int semitones) {
    if (semitones == 0) return chord;
    final parts = chord.split('/');
    final main = parts[0];
    final bass = parts.length > 1 ? parts[1] : null;
    final transposedMain = _transposeSingle(main, semitones);
    if (bass != null) {
      final transposedBass = _transposeSingle(bass, semitones);
      return '$transposedMain/$transposedBass';
    }
    return transposedMain;
  }

  static String _transposeSingle(String chord, int semitones) {
    String? root;
    for (final candidate in _allRoots) {
      if (chord.startsWith(candidate)) {
        root = candidate;
        break;
      }
    }
    if (root == null) return chord;

    final rest = chord.substring(root.length);
    final normalized = _flatToSharp[root] ?? root;
    final idx = _chromatic.indexOf(normalized);
    if (idx == -1) return chord;

    final newIdx = ((idx + semitones) % 12 + 12) % 12;
    final newRoot = _chromatic[newIdx];
    final displayRoot = root.contains('b')
        ? (_sharpToFlat[newRoot] ?? newRoot)
        : newRoot;
    return '$displayRoot$rest';
  }

  static String transposeKey(String key, int semitones) {
    if (semitones == 0) return key;
    final normalized = _flatToSharp[key] ?? key;
    final idx = _chromatic.indexOf(normalized);
    if (idx == -1) return key;
    final newIdx = ((idx + semitones) % 12 + 12) % 12;
    return _chromatic[newIdx];
  }
}
