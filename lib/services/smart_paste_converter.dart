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

  static final _inlineChordStripRegex = RegExp(
    r'\[[A-G][#b]?(?:m|maj|min|dim|aug|sus\d?|add\d+|M)?\d*(?:/[A-G][#b]?)?\]',
  );

  static final _sectionHeaderRegex = RegExp(
    r'\[(Intro|Verse\s*\d*|Verse|Chorus|Pre-?Chorus|PreChorus|Bridge|Outro|Interlude|Solo|Tag|Hook|Refrain|Ending|Coda|Break|Instrumental|Main\s*\d*|Riff)\b[^\]]*\]',
    caseSensitive: false,
  );

  static final _junkLineRegex = RegExp(
    r'^\s*(?:tuning|capo|difficulty|author|artist|album|year|genre|tabbed|submitted|corrected|ultimate guitar|e-chords|chordify|ver\.|version|tab\s+by|chords?\s+by|key\s*:|played\s+with|please\s+rate|rate\s+this|this\s+is\s+not\s+official)\b.*$',
    caseSensitive: false,
  );

  static final _authorTipKeywordsRegex = RegExp(
    r'(?:pluck|strum|freestyle|barre|learn|optional|recommend|repeat|whole\s+song|electric\s+part|emotions?|bass\s+string|1\s+strum|tuning|capo|play|note|use|add|change|before\s+doing)',
    caseSensitive: false,
  );

  static const _metadataKeys = {
    'title',
    't',
    'artist',
    'a',
    'subtitle',
    'st',
    'key',
    'capo',
    'tempo',
    'youtube',
    'local_audio',
    'local-audio',
    'audio',
  };

  // ---------- PUBLIC: RAW CLEANING ----------

  static String cleanRawText(String input) {
    var text = input.replaceAll(RegExp(r'\[\/?tab\]', caseSensitive: false), '');
    final lines = text.split('\n');
    final out = <String>[];

    for (final raw in lines) {
      final line = raw.replaceAll('\r', '').trimRight();
      final trimmed = line.trim();

      if (trimmed.isEmpty) {
        if (out.isNotEmpty && out.last.trim().isNotEmpty) {
          out.add('');
        }
        continue;
      }

      if (_isAsciiTabLine(trimmed)) continue;
      if (_isLegendLine(trimmed)) continue;
      if (_isAuthorTipLine(trimmed)) continue;
      if (_junkLineRegex.hasMatch(trimmed)) continue;

      out.add(line);
    }

    while (out.isNotEmpty && out.first.trim().isEmpty) {
      out.removeAt(0);
    }
    while (out.isNotEmpty && out.last.trim().isEmpty) {
      out.removeLast();
    }

    return _rejoinFragmentedLines(out.join('\n'));
  }

  static String stripMetadata(String content) {
    final out = <String>[];
    for (final line in content.split('\n')) {
      final t = line.trim();
      if (t.startsWith('{') && t.endsWith('}')) {
        final inner = t.substring(1, t.length - 1).trim();
        final key = inner.split(':').first.trim().toLowerCase();
        if (_metadataKeys.contains(key)) continue;
      }
      out.add(line);
    }
    return out.join('\n').trim();
  }

  static String detectKeyFromContent(String content) {
    final chords = extractAllChords(content);
    if (chords.isEmpty) return 'C';
    return detectKeyFromChords(chords);
  }

  // ---------- PUBLIC: HTML EXTRACTION ----------

  static String? extractChordSheetFromHtml(String html) {
    if (html.isEmpty) return null;

    String? bestText;
    int bestScore = 0;

    final preMatches = RegExp(r'<pre[^>]*>([\s\S]*?)</pre>', caseSensitive: false)
        .allMatches(html);
    for (final m in preMatches) {
      final decoded = _stripTagsAndDecode(m.group(1)!);
      final cleaned = cleanRawText(decoded);
      final score = scoreChordSheet(cleaned);
      if (score > bestScore) {
        bestScore = score;
        bestText = cleaned;
      }
    }

    if (bestScore < 4) {
      final codeMatches =
          RegExp(r'<code[^>]*>([\s\S]*?)</code>', caseSensitive: false)
              .allMatches(html);
      for (final m in codeMatches) {
        final decoded = _stripTagsAndDecode(m.group(1)!);
        final cleaned = cleanRawText(decoded);
        final score = scoreChordSheet(cleaned);
        if (score > bestScore) {
          bestScore = score;
          bestText = cleaned;
        }
      }
    }

    if (bestScore < 4) {
      final divPattern = RegExp(
        r'<(?:div|section|article)[^>]*class="[^"]*(?:chord|tab|lyric|content|sheet|body)[^"]*"[^>]*>([\s\S]*?)</(?:div|section|article)>',
        caseSensitive: false,
      );
      for (final m in divPattern.allMatches(html)) {
        final decoded = _stripTagsAndDecode(m.group(1)!);
        final cleaned = cleanRawText(decoded);
        final score = scoreChordSheet(cleaned);
        if (score > bestScore) {
          bestScore = score;
          bestText = cleaned;
        }
      }
    }

    if (bestText == null || bestScore < 3) return null;
    return bestText;
  }

  static int scoreChordSheet(String text) {
    if (text.trim().isEmpty) return 0;
    int score = 0;
    for (final line in text.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (_isAsciiTabLine(t)) {
        score -= 10;
        continue;
      }
      if (_isLegendLine(t) || _isAuthorTipLine(t)) continue;
      if (_isChordLine(t)) score += 2;
      if (_inlineChordRegex.hasMatch(t)) score += 3;
    }
    return score;
  }

  // ---------- PUBLIC: KEY DETECTION ----------

  static String detectKeyFromChords(List<String> chords) {
    if (chords.isEmpty) return 'C';

    final rootCounts = <String, int>{};
    final majorCounts = <String, int>{};
    final minorCounts = <String, int>{};

    void addChord(String c, int weight) {
      final rootMatch = RegExp(r'^([A-G][#b]?)').firstMatch(c);
      if (rootMatch == null) return;
      final root = rootMatch.group(1)!;
      final rest = c.substring(root.length);
      final isMinor = rest.startsWith('m') && !rest.startsWith('maj');
      rootCounts[root] = (rootCounts[root] ?? 0) + weight;
      if (isMinor) {
        minorCounts[root] = (minorCounts[root] ?? 0) + weight;
      } else {
        majorCounts[root] = (majorCounts[root] ?? 0) + weight;
      }
    }

    for (var i = 0; i < chords.length; i++) {
      int weight = 1;
      if (i == 0) weight += 3;
      if (i == chords.length - 1) weight += 2;
      addChord(chords[i], weight);
    }

    if (rootCounts.isEmpty) return 'C';

    final sorted = rootCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = sorted.first;

    final topMajor = majorCounts[top.key] ?? 0;
    final topMinor = minorCounts[top.key] ?? 0;
    final topIsMinor = topMinor > topMajor;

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
      if (second.value >= top.value * 0.75) {
        final secondMajor = majorCounts[second.key] ?? 0;
        final secondMinor = minorCounts[second.key] ?? 0;
        final secondIsMinor = secondMinor > secondMajor;

        final expectedRelMinor = relativeMinorRoots[top.key];
        if (!topIsMinor &&
            expectedRelMinor != null &&
            second.key == expectedRelMinor &&
            secondIsMinor) {
          return '${second.key}m';
        }

        final expectedRelMajor = relativeMajorRoots[top.key];
        if (topIsMinor &&
            expectedRelMajor != null &&
            second.key == expectedRelMajor &&
            !secondIsMinor &&
            second.value >= top.value * 0.9) {
          return second.key;
        }
      }
    }

    return topIsMinor ? '${top.key}m' : top.key;
  }

  static List<String> extractAllChords(String content) {
    final out = <String>[];

    final inlineMatches = _inlineChordRegex.allMatches(content).toList();
    if (inlineMatches.isNotEmpty) {
      for (final m in inlineMatches) {
        out.add(m.group(1)!);
      }
      return out;
    }

    for (final line in content.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (_isAsciiTabLine(trimmed)) continue;
      final tokens = trimmed.split(RegExp(r'\s+'));
      for (final t in tokens) {
        if (t.isEmpty) continue;
        if (_chordTokenRegex.hasMatch(t)) {
          out.add(t);
        }
      }
    }
    return out;
  }

  // ---------- PUBLIC: SMART CONVERT ----------

  static String? convert(String input) {
    try {
      if (input.trim().isEmpty) return null;

      // 1. Strip [tab] tags and raw junk / fragmented line joins
      var text = input.replaceAll(RegExp(r'\[\/?tab\]', caseSensitive: false), '');
      text = cleanRawText(text);

      // 2. Separate metadata (preserve title/artist/etc., drop old key anywhere)
      final preservedMeta = <String>[];
      String? existingKey;
      final bodyLines = <String>[];

      for (final line in text.split('\n')) {
        final t = line.trim();
        if (t.startsWith('{') && t.endsWith('}')) {
          final inner = t.substring(1, t.length - 1).trim();
          final colon = inner.indexOf(':');
          if (colon > 0) {
            final k = inner.substring(0, colon).trim().toLowerCase();
            if (k == 'key') {
              existingKey = inner.substring(colon + 1).trim();
              continue;
            }
            if (_metadataKeys.contains(k)) {
              preservedMeta.add(t);
              continue;
            }
          }
        }
        bodyLines.add(line);
      }

      // 3. Convert section labels ([Intro] -> {comment: Intro})
      final sectionConverted = <String>[];
      for (final line in bodyLines) {
        var l = line;
        if (_sectionHeaderRegex.hasMatch(l)) {
          l = l.replaceAllMapped(_sectionHeaderRegex, (m) {
            final full = m.group(0)!;
            final name = full.substring(1, full.length - 1).trim();
            return '{comment: $name}';
          });
        }
        sectionConverted.add(l);
      }

      // 4. Merge plain chord-over-lyric lines and wrap standalone chord lines
      final hasInlineChords = sectionConverted.any(
        (l) => _inlineChordRegex.hasMatch(l) && !_isAsciiTabLine(l.trim()),
      );

      final mergedLines = <String>[];
      if (hasInlineChords) {
        for (final line in sectionConverted) {
          final trimmed = line.trim();
          if (_isChordLine(trimmed) && _inlineChordRegex.allMatches(trimmed).length >= 2) {
            final chords = _inlineChordRegex
                .allMatches(trimmed)
                .map((m) => m.group(1)!)
                .toList();
            mergedLines.add(chords.map((c) => '[$c]').join('  '));
          } else {
            mergedLines.add(line);
          }
        }
      } else {
        var i = 0;
        while (i < sectionConverted.length) {
          final line = sectionConverted[i];
          final trimmed = line.trim();
          if (trimmed.isEmpty || trimmed.startsWith('{comment:')) {
            mergedLines.add(line);
            i++;
            continue;
          }

          if (_isChordLine(trimmed)) {
            final nextLine = i + 1 < sectionConverted.length
                ? sectionConverted[i + 1]
                : null;
            final nextTrimmed = nextLine?.trim() ?? '';

            final canMergeWithLyric = nextLine != null &&
                nextTrimmed.isNotEmpty &&
                !_isChordLine(nextTrimmed) &&
                !nextTrimmed.startsWith('{comment:') &&
                !(nextTrimmed.startsWith('{') && nextTrimmed.endsWith('}'));

            if (canMergeWithLyric) {
              mergedLines.add(_mergeChordLyric(line, nextLine));
              i += 2;
            } else {
              // Standalone chord line (intro/interlude) -> wrap every chord
              final chords = _chordFindRegex
                  .allMatches(trimmed)
                  .map((m) => m.group(0)!)
                  .toList();
              if (chords.isNotEmpty) {
                mergedLines.add(chords.map((c) => '[$c]').join('  '));
              } else {
                mergedLines.add(line);
              }
              i++;
            }
          } else {
            mergedLines.add(line);
            i++;
          }
        }
      }

      // 5. Rebuild body cleanly
      final cleanedBody = mergedLines.join('\n');
      final bodyTrimmed = _collapseBlankLines(cleanedBody);

      // 6. Detect true key from all chords (inline + standalone)
      final allChords = extractAllChords(bodyTrimmed);
      final detectedKey = allChords.isNotEmpty
          ? detectKeyFromChords(allChords)
          : (existingKey ?? 'C');

      // 7. Compose final output: preserved metadata + single {key: detectedKey} + body
      final outBuffer = StringBuffer();
      for (final m in preservedMeta) {
        outBuffer.writeln(m);
      }
      outBuffer.writeln('{key: $detectedKey}');
      outBuffer.writeln();
      outBuffer.write(bodyTrimmed);

      final result = outBuffer.toString().trimRight();
      if (result == input.trimRight()) return null;
      return result;
    } catch (_) {
      return null;
    }
  }

  // ---------- INTERNAL ----------

  static String _rejoinFragmentedLines(String text) {
    final lines = text.split('\n');

    bool isFragmentLine(String l) {
      final t = l.trim();
      if (t.isEmpty) return false;
      if (t.startsWith('{') && t.endsWith('}')) return false;
      if (_isAsciiTabLine(t)) return false;
      if (_isLegendLine(t) || _isAuthorTipLine(t)) return false;
      if (t.startsWith('[') &&
          t.endsWith(']') &&
          !_inlineChordRegex.hasMatch(t)) {
        return false; // section header [Intro] etc.
      }

      final noChords = t.replaceAll(_inlineChordStripRegex, '').trim();
      if (noChords.isEmpty) {
        final chordCount = _inlineChordRegex.allMatches(t).length;
        if (chordCount >= 2) return false; // standalone multi-chord line
        return true; // single chord fragment
      }

      final words = noChords
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .length;
      return words <= 2 && t.length <= 28;
    }

    final out = <String>[];
    var i = 0;

    while (i < lines.length) {
      final cur = lines[i];
      if (!isFragmentLine(cur)) {
        out.add(cur);
        i++;
        continue;
      }

      var j = i;
      while (j < lines.length && isFragmentLine(lines[j])) {
        j++;
      }

      final runLen = j - i;
      if (runLen >= 3 ||
          (runLen == 2 &&
              (_inlineChordRegex.hasMatch(lines[i]) ||
                  _inlineChordRegex.hasMatch(lines[i + 1]) ||
                  lines[i].trim().length <= 12 ||
                  lines[i + 1].trim().length <= 12))) {
        var merged = lines[i].trim();
        for (var k = i + 1; k < j; k++) {
          final next = lines[k].trim();
          final prevNoChord = merged.replaceAll(_inlineChordStripRegex, '');
          final nextTextOnly = next.replaceAll(_inlineChordStripRegex, '');
          final nextStartsWithChord =
              _inlineChordRegex.hasMatch(next) && next.startsWith('[');

          bool joinNoSpace = false;

          // Case: "Sab" + "[C]ay" -> "Sab[C]ay" (chord mid-word, no newline/space)
          if (nextStartsWithChord &&
              prevNoChord.length <= 4 &&
              !prevNoChord.contains(' ') &&
              nextTextOnly.length <= 4) {
            joinNoSpace = true;
          }

          // Case: "...[" + "]..." accidental bracket split
          if (merged.endsWith('[') || next.startsWith(']')) {
            joinNoSpace = true;
          }

          merged += (joinNoSpace ? '' : ' ') + next;
        }
        out.add(merged);
        i = j;
      } else {
        out.add(cur);
        i++;
      }
    }

    return out.join('\n');
  }

  static bool _isAsciiTabLine(String line) {
    var l = line.trim();
    l = l.replaceFirst(RegExp(r'^(?:\[[A-G][#b]?[^\]]*\]\s*)+'), '');
    if (l.isEmpty) return false;

    if (RegExp(r'^[eEBGDA]\s*\|[\s\-0-9hpbrstxX/\\~^()|]+$').hasMatch(l)) {
      return true;
    }
    final dashCount = '-'.allMatches(l).length;
    if (l.contains('|') &&
        dashCount >= 5 &&
        RegExp(r'^[eEBGDA\s|0-9hpbrstxX/\\~^()\-]+$').hasMatch(l)) {
      return true;
    }
    return false;
  }

  static bool _isLegendLine(String line) {
    final t = line.trim();
    if (t.isEmpty) return false;
    if (RegExp(r'^\*{3,}$').hasMatch(t)) return true;
    if (RegExp(r'^\|\s*[hpbr/\\~xX]\s+\w+.*$').hasMatch(t)) return true;
    if (RegExp(
      r'^(?:h|p|b|r|/|\\|~|x)\s+[-–—]?\s*(?:hammer-on|pull-off|slide|bend|release|harmonic|mute|tap)\b.*$',
      caseSensitive: false,
    ).hasMatch(t)) {
      return true;
    }
    return false;
  }

  static bool _isAuthorTipLine(String line) {
    final t = line.trim();
    if (t.isEmpty) return false;
    if (t.startsWith('(') && t.endsWith(')')) {
      if (t.length >= 35) return true;
      if (_authorTipKeywordsRegex.hasMatch(t)) return true;
    }
    if (t.startsWith('(') && _authorTipKeywordsRegex.hasMatch(t)) {
      return true;
    }
    return false;
  }

  static bool _isChordLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return false;

    if (trimmed.contains('[')) {
      final stripped = trimmed.replaceAll(_inlineChordStripRegex, '').trim();
      if (stripped.isEmpty && _inlineChordRegex.hasMatch(trimmed)) {
        return true;
      }
    }

    final tokens = trimmed.split(RegExp(r'\s+'));
    if (tokens.isEmpty) return false;
    return tokens.every((t) => _chordTokenRegex.hasMatch(t));
  }

  static String _mergeChordLyric(String chordLine, String lyricLine) {
    final trimmedChords = chordLine.trim();
    if (_inlineChordRegex.hasMatch(trimmedChords)) {
      return '$trimmedChords$lyricLine';
    }

    final matches = _chordFindRegex.allMatches(chordLine).toList();
    if (matches.isEmpty) return lyricLine;

    final buffer = StringBuffer();
    var lyricIndex = 0;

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

  static String _collapseBlankLines(String text) {
    final out = <String>[];
    var lastBlank = false;
    for (final line in text.split('\n')) {
      final isBlank = line.trim().isEmpty;
      if (isBlank && lastBlank) continue;
      out.add(isBlank ? '' : line.trimRight());
      lastBlank = isBlank;
    }
    return out.join('\n').trim();
  }

  static String _stripTagsAndDecode(String s) {
    var out = s;
    out = out.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    out = out.replaceAll(RegExp(r'</p>', caseSensitive: false), '\n');
    out = out.replaceAll(RegExp(r'</div>', caseSensitive: false), '\n');
    out = out.replaceAll(RegExp(r'<[^>]+>'), '');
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
}
