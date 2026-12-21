
class ParsedChord {
  final String name;
  final int position;
  ParsedChord({required this.name, required this.position});
}

class ParsedLine {
  final String text;
  final List<ParsedChord> chords;
  ParsedLine({required this.text, this.chords = const []});
}

class ParsedSection {
  final String name;
  final List<ParsedLine> lines;
  ParsedSection({this.name = '', this.lines = const []});
}

class TimelineChord {
  final String timestamp;
  final String name;
  TimelineChord({required this.timestamp, required this.name});
}

enum ParseMode { lyric, timeline }

class ParsedSong {
  final String title;
  final String artist;
  final String key;
  final int capo;
  final int tempo;
  final String youtube;
  final String localAudio;
  final ParseMode mode;
  final List<ParsedSection> sections;
  final List<TimelineChord> timelineChords;

  ParsedSong({
    this.title = '',
    this.artist = '',
    this.key = 'C',
    this.capo = 0,
    this.tempo = 0,
    this.youtube = '',
    this.localAudio = '',
    this.mode = ParseMode.lyric,
    this.sections = const [],
    this.timelineChords = const [],
  });
}

class ChordProParser {
  static final _timelineRegex =
      RegExp(r'\[(\d{1,2}:\d{2}(?::\d{2})?)\]\s*([A-G][^\s\[]*)');

  static ParsedSong parse(String content) {
    final lines = content.split('\n');
    final meta = <String, String>{};
    final bodyLines = <String>[];

    for (final raw in lines) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
        final inner = trimmed.substring(1, trimmed.length - 1).trim();
        final colonIdx = inner.indexOf(':');
        if (colonIdx > 0) {
          final key = inner.substring(0, colonIdx).trim().toLowerCase();
          final value = inner.substring(colonIdx + 1).trim();
          switch (key) {
            case 'title':
            case 't':
              meta['title'] = value;
              break;
            case 'artist':
            case 'a':
            case 'subtitle':
            case 'st':
              meta['artist'] = value;
              break;
            case 'key':
              meta['key'] = value;
              break;
            case 'capo':
              meta['capo'] = value;
              break;
            case 'tempo':
              meta['tempo'] = value;
              break;
            case 'youtube':
              meta['youtube'] = value;
              break;
            case 'local_audio':
            case 'local-audio':
            case 'audio':
              meta['local_audio'] = value;
              break;
            case 'comment':
            case 'c':
              bodyLines.add('{comment:$value}');
              break;
          }
        }
      } else {
        bodyLines.add(raw);
      }
    }

    final hasTimeline =
        bodyLines.any((line) => _timelineRegex.hasMatch(line));
    final mode = hasTimeline ? ParseMode.timeline : ParseMode.lyric;

    if (mode == ParseMode.timeline) {
      final timelineChords = <TimelineChord>[];
      for (final raw in bodyLines) {
        for (final match in _timelineRegex.allMatches(raw)) {
          timelineChords.add(TimelineChord(
            timestamp: match.group(1)!,
            name: match.group(2)!,
          ));
        }
      }
      return ParsedSong(
        title: meta['title'] ?? '',
        artist: meta['artist'] ?? '',
        key: meta['key'] ?? 'C',
        capo: int.tryParse(meta['capo'] ?? '') ?? 0,
        tempo: int.tryParse(meta['tempo'] ?? '') ?? 0,
        youtube: meta['youtube'] ?? '',
        localAudio: meta['local_audio'] ?? '',
        mode: mode,
        timelineChords: timelineChords,
      );
    }

    final sections = <ParsedSection>[];
    var currentName = '';
    final currentLines = <ParsedLine>[];

    void flush() {
      if (currentLines.isNotEmpty || currentName.isNotEmpty) {
        sections.add(ParsedSection(
          name: currentName,
          lines: List<ParsedLine>.from(currentLines),
        ));
        currentLines.clear();
      }
      currentName = '';
    }

    for (final raw in bodyLines) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('{comment:') && trimmed.endsWith('}')) {
        flush();
        currentName = trimmed
            .substring('{comment:'.length, trimmed.length - 1)
            .trim();
        continue;
      }

      final chords = <ParsedChord>[];
      final textBuffer = StringBuffer();
      var i = 0;
      var textPos = 0;

      while (i < raw.length) {
        if (raw[i] == '[') {
          final close = raw.indexOf(']', i);
          if (close != -1) {
            final chordName = raw.substring(i + 1, close);
            if (_isChordLike(chordName)) {
              chords.add(ParsedChord(name: chordName, position: textPos));
              i = close + 1;
              continue;
            }
          }
        }
        textBuffer.write(raw[i]);
        textPos++;
        i++;
      }

      currentLines.add(ParsedLine(
        text: textBuffer.toString(),
        chords: chords,
      ));
    }
    flush();

    return ParsedSong(
      title: meta['title'] ?? '',
      artist: meta['artist'] ?? '',
      key: meta['key'] ?? 'C',
      capo: int.tryParse(meta['capo'] ?? '') ?? 0,
      tempo: int.tryParse(meta['tempo'] ?? '') ?? 0,
      youtube: meta['youtube'] ?? '',
      localAudio: meta['local_audio'] ?? '',
      mode: mode,
      sections: sections,
    );
  }

  static bool _isChordLike(String s) {
    if (s.trim().isEmpty) return false;
    final first = s[0];
    return first.codeUnitAt(0) >= 65 && first.codeUnitAt(0) <= 71; // A-G
  }
}
