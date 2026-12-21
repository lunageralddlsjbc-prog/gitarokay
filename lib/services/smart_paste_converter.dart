import 'dart:convert';

class SmartPasteConverter {
  static final _chordTokenRegex = RegExp(
    r'^[A-G][#b]?(?:m|maj|min|dim|aug|sus\d?|add\d+|M)?\d*(?:/[A-G][#b]?)?$',
  );

  static final _chordFindRegex = RegExp(
    r'[A-G][#b]?(?:m|maj|min|dim|aug|sus\d?|add\d+|M)?\d*(?:/[A-G][#b]?)?',
  );

  static final _inlineChordRegex = RegExp(
    r'\[([A-G][#b]?(?:m|maj|min|dim|aug|sus\d?|add\d+|M)?\d*(?:/[A-G][#b]?)?)\]',
  );

  static final _sectionHeaderRegex = RegExp(
    r'^\[(Intro|Verse|Chorus|Bridge|Outro|Pre-?Chorus|PreChorus|Tag|Interlude|Solo|Hook|Refrain|Ending|Coda|Break|Instrumental|Riff|Main)\b[^\]]*\]$',
    caseSensitive: false,
  );

  static final _junkLineRegex = RegExp(
    r'^\s*(?:tuning|capo|difficulty|author|artist|album|year|genre|tabbed|submitted|corrected|ultimate guitar|e-chords|chordify|ver\.|version|tab\s+by|chords?\s+by|key\s*:|played\s+with|please\s+rate|rate\s+this|this\s+is\s+not\s+official)\b.*$',
    caseSensitive: false,
  );

  // ---------- PUBLIC: HTML EXTRACTION ----------

  /// Attempts to extract a clean chord-sheet text from a fetched HTML page.
  /// Returns null if nothing chord-sheet-like was found.
  static String? extractChordSheetFromHtml(String html) {
    if (html.isEmpty) return null;

    String? bestText;
    int bestScore = 0;

    // Strategy 1: <pre> blocks (E-Chords, Chordie, many tab sites)
    final preMatches = RegExp(r'<pre[^>]*>([\s\S]*?)</pre>', caseSensitive: false)
        .allMatches(html);
    for (final m in preMatches) {
      final decoded = _stripTagsAndDecode(m.group(1)!);
      final score = scoreChordSheet(decoded);
      if (score > bestScore) {
        bestScore = score;
        bestText = decoded;
      }
    }

    // Strategy 2: <code> blocks
    if (bestScore < 4) {
      final codeMatches =
          RegExp(r'<code[^>]*>([\s\S]*?)</code>', caseSensitive: false)
              .allMatches(html);
      for (final m in codeMatches) {
        final decoded = _stripTagsAndDecode(m.group(1)!);
        final score = scoreChordSheet(decoded);
        if (score > bestScore) {
          bestScore = score;
          bestText = decoded;
        }
      }
    }

    // Strategy 3: div containers whose class hints chord/tab content
    if (bestScore < 4) {
      final divPattern = RegExp(
        r'<(?:div|section|article)[^>]*class="[^"]*(?:chord|tab|lyric|content|sheet|body)[^"]*"[^>]*>([\s\S]*?)</(?:div|section|article)>',
        caseSensitive: false,
      );
      for (final m in divPattern.allMatches(html)) {
        final decoded = _stripTagsAndDecode(m.group(1)!);
        final score = scoreChordSheet(decoded);
        if (score > bestScore) {
          bestScore = score;
          bestText = decoded;
        }
      }
    }

    if (bestText == null || bestScore < 3) return null;
    return _cleanExtractedText(bestText);
  }

  /// Returns a heuristic score for how chord-sheet-like a text is.
  static int scoreChordSheet(String text) {
    if (text.trim().isEmpty) return 0;
    int score = 0;
    final lines = text.split('\n');
    for (final line in lines) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (_isChordLine(t)) score += 2;
      if (_inlineChordRegex.hasMatch(t)) score += 3;
    }
    return score;
  }

  // ---------- PUBLIC: KEY DETECTION ----------

  /// Detects the true key from a list of chord names (in order).
  static String detectKeyFromChords(List<String> chords) {
    if (chords.isEmpty) return 'C';

    final rootCounts = <String, int>{};
    final majorCounts = <String, int>{};
    final minorCounts = <String, int>{};

    for (final c in chords) {
      final rootMatch = RegExp(r'^([A-G][#b]?)').firstMatch(c);
      if (rootMatch == null) continue;
      final root = rootMatch.group(1)!;
      final rest = c.substring(root.length);
      final isMinor = rest.startsWith('m') && !rest.startsWith('maj');

      rootCounts[root] = (rootCounts[root] ?? 0) + 1;
      if (isMinor) {
        minorCounts[root] = (minorCounts[root] ?? 0) + 1;
      } else {
        majorCounts[root] = (majorCounts[root] ?? 0) + 1;
      }
    }

    if (rootCounts.isEmpty) return 'C';

    final sorted = rootCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = sorted.first;

    final topMajor = majorCounts[top.key] ?? 0;
    final topMinor = minorCounts[top.key] ?? 0;
    final topIsMinor = topMinor > topMajor;

    // Relative minor check (e.g. C↔Am, G↔Em, D↔Bm)
    const relativeMinorRoots = {
      'C': 'A', 'C#': 'A#', 'Db': 'Bb', 'D': 'B', 'Eb': 'C', 'D#': 'C',
      'E': 'C#', 'F': 'D', 'F#': 'D#', 'Gb': 'Eb', 'G': 'E', 'Ab': 'F',
      'G#': 'F', 'A': 'F#', 'Bb': 'G', 'A#': 'G', 'B': 'G#',
    };
    const relativeMajorRoots = {
      'A': 'C', 'A#': 'C#', 'Bb': 'Db', 'B': 'D', 'C': 'Eb', 'C#': 'E',
      'D': 'F', 'D#': 'F#', 'Eb': 'Gb', 'E': 'G', 'F': 'Ab', 'F#': 'A',
      'G': 'Bb', 'G#': 'B', 'Ab': 'B',
    };

    if (sorted.length > 1) {
      final second = sorted[1];
      if (second.value >= top.value * 0.8) {
        final secondMajor = majorCounts[second.key] ?? 0;
        final secondMinor = minorCounts[second.key] ?? 0;
        final secondIsMinor = secondMinor > secondMajor;

        // Case 1: top is major, second is its relative minor & clearly minor
        final expectedRelMinor = relativeMinorRoots[top.key];
        if (!topIsMinor &&
            expectedRelMinor != null &&
            second.key == expectedRelMinor &&
            secondIsMinor) {
          return '${second.key}m';
        }

        // Case 2: top is minor, second is its relative major & clearly major
        final expectedRelMajor = relativeMajorRoots[top.key];
        if (topIsMinor &&
            expectedRelMajor != null &&
            second.key == expectedRelMajor &&
            !secondIsMinor) {
          // If major is nearly as common, prefer major (more common in pop)
          if (second.value >= top.value * 0.9) {
            return second.key;
          }
        }
      }
    }

    return topIsMinor ? '${top.key}m' : top.key;
  }

  /// Extracts all chord names from a chord-sheet string (inline OR chord-line).
  static List<String> extractAllChords(String content) {
    final out = <String>[];

    // Prefer inline format
    final inlineMatches = _inlineChordRegex.allMatches(content).toList();
    if (inlineMatches.isNotEmpty) {
      for (final m in inlineMatches) {
        out.add(m.group(1)!);
      }
      return out;
    }

    // Fall back to chord-line detection
    for (final line in content.split('\n')) {
      final tokens = line.trim().split(RegExp(r'\s+'));
      if (tokens.isEmpty) continue;
      for (final t in tokens) {
        if (t.isEmpty) continue;
        if (_chordTokenRegex.hasMatch(t)) {
          out.add(t);
        }
      }
    }
    return out;
  }

  // ---------- PUBLIC: SMART CONVERT (existing behavior + section headers) ----------

  static String? convert(String input) {
    try {
      if (input.trim().isEmpty) return null;

      // Preprocess section headers ([Verse] → {comment: Verse}) even if already ChordPro
      final processed = _convertSectionHeaders(input);

      // If already ChordPro (inline chords or timeline), return modified-if-changed
      if (RegExp(r'\[(?:[A-G][#b]|\d+:\d+)').hasMatch(processed)) {
        return processed == input ? null : processed;
      }

      final lines = processed.split('\n');
      final output = <String>[];
      final allChords = <String>[];

      int i = 0;
      while (i < lines.length) {
        final line = lines[i];
        final trimmed = line.trim();

        // Keep already-converted section headers
        if (trimmed.startsWith('{comment:') && trimmed.endsWith('}')) {
          output.add(line);
          i++;
          continue;
        }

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

      final key = detectKeyFromChords(allChords);
      final hasKey = processed
          .split('\n')
          .any((l) => RegExp(r'^\s*\{key\s*:', caseSensitive: false).hasMatch(l));
      final header = hasKey ? '' : '{key: $key}';

      if (header.isEmpty) return output.join('\n');
      return '$header\n${output.join('\n')}';
    } catch (_) {
      return null;
    }
  }

  // ---------- INTERNAL ----------

  static String _convertSectionHeaders(String input) {
    final lines = input.split('\n');
    final out = <String>[];
    for (final line in lines) {
      final trimmed = line.trim();
      final m = _sectionHeaderRegex.firstMatch(trimmed);
      if (m != null) {
        final name = trimmed.substring(1, trimmed.length - 1).trim();
        out.add('{comment: $name}');
      } else {
        out.add(line);
      }
    }
    return out.join('\n');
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

  static String _stripTagsAndDecode(String s) {
    var out = s;
    // Convert <br> and </p> to newlines
    out = out.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    out = out.replaceAll(RegExp(r'</p>', caseSensitive: false), '\n');
    out = out.replaceAll(RegExp(r'</div>', caseSensitive: false), '\n');
    // Strip remaining tags
    out = out.replaceAll(RegExp(r'<[^>]+>'), '');
    // Decode entities
    out = _decodeHtmlEntities(out);
    return out;
  }

  static String _decodeHtmlEntities(String s) {
    return s
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&#x2F;', '/')
        .replaceAll('&#x60;', '`')
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!) ?? 63;
      return String.fromCharCode(code);
    });
  }

  static String _cleanExtractedText(String text) {
    final lines = text.split('\n');
    final out = <String>[];
    for (final line in lines) {
      final t = line.trim();
      if (_junkLineRegex.hasMatch(t)) continue;
      if (t.startsWith('http://') || t.startsWith('https://')) continue;
      out.add(line.replaceAll('\r', '').trimRight());
    }
    while (out.isNotEmpty && out.first.trim().isEmpty) {
      out.removeAt(0);
    }
    while (out.isNotEmpty && out.last.trim().isEmpty) {
      out.removeLast();
    }
    return out.join('\n');
  }
}
