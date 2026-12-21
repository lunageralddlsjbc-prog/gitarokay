class SmartPasteConverter {
  static final _chordTokenRegex = RegExp(
    r'^[A-G][#b]?(?:m|maj|min|dim|aug|sus\d?|add\d+|M)?\d*(?:/[A-G][#b]?)?$',
  );

  static final _chordFindRegex = RegExp(
    r'[A-G][#b]?(?:m|maj|min|dim|aug|sus\d?|add\d+|M)?\d*(?:/[A-G][#b]?)?',
  );

  /// Returns converted ChordPro text, or null if input was empty or already
  /// in ChordPro format (inline `[Chord]` or timeline `[mm:ss]`).
  static String? convert(String input) {
    try {
      if (input.trim().isEmpty) return null;

      // Already ChordPro? (inline chords or timeline)
      if (RegExp(r'\[(?:[A-G][#b]|\d+:\d+)').hasMatch(input)) {
        return null;
      }

      final lines = input.split('\n');
      final output = <String>[];
      final allChords = <String>[];

      int i = 0;
      while (i < lines.length) {
        final line = lines[i];
        if (_isChordLine(line) &&
            i + 1 < lines.length &&
            !_isChordLine(lines[i + 1])) {
          final chords = _chordFindRegex
              .allMatches(line)
              .map((m) => m.group(0)!)
              .toList();
          allChords.addAll(chords);
          output.add(_mergeChordLyric(line, lines[i + 1]));
          i += 2;
        } else {
          output.add(line);
          i++;
        }
      }

      final key = _detectKey(allChords);
      final hasKey = lines.any((l) =>
          RegExp(r'^\s*\{key\s*:', caseSensitive: false).hasMatch(l));
      final header = hasKey ? '' : '{key: $key}';

      if (header.isEmpty) return output.join('\n');
      return '$header\n${output.join('\n')}';
    } catch (_) {
      return null;
    }
  }

  static bool _isChordLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return false;
    final tokens = trimmed.split(RegExp(r'\s+'));
    if (tokens.isEmpty) return false;
    return tokens.every((t) => _chordTokenRegex.hasMatch(t));
  }

  static String _mergeChordLyric(String chordLine, String lyricLine) {
    final matches = _chordFindRegex.allMatches(chordLine).toList();
    if (matches.isEmpty) return lyricLine;

    final buffer = StringBuffer();
    int lyricIndex = 0;

    for (final m in matches) {
      final chord = m.group(0)!;
      final targetPos =
          m.start > lyricLine.length ? lyricLine.length : m.start;

      while (lyricIndex < targetPos && lyricIndex < lyricLine.length) {
        buffer.write(lyricLine[lyricIndex]);
        lyricIndex++;
      }
      buffer.write('[$chord]');
    }

    while (lyricIndex < lyricLine.length) {
      buffer.write(lyricLine[lyricIndex]);
      lyricIndex++;
    }

    return buffer.toString().trimRight();
  }

  static String _detectKey(List<String> chords) {
    if (chords.isEmpty) return 'C';

    final rootCounts = <String, int>{};
    for (final c in chords) {
      final match = RegExp(r'^([A-G][#b]?)').firstMatch(c);
      if (match != null) {
        final root = match.group(1)!;
        rootCounts[root] = (rootCounts[root] ?? 0) + 1;
      }
    }
    if (rootCounts.isEmpty) return 'C';

    final mostCommonRoot = rootCounts.entries
        .reduce((a, b) => a.value >= b.value ? a : b)
        .key;

    final chordsOfRoot =
        chords.where((c) => c.startsWith(mostCommonRoot)).toList();
    final minorCount = chordsOfRoot.where((c) {
      final rest = c.substring(mostCommonRoot.length);
      return rest.startsWith('m') && !rest.startsWith('maj');
    }).length;

    if (minorCount > chordsOfRoot.length / 2) {
      return '${mostCommonRoot}m';
    }
    return mostCommonRoot;
  }
}
