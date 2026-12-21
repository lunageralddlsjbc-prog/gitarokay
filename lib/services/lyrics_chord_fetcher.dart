import 'dart:convert';
import 'package:http/http.dart' as http;

class LyricsFetchResult {
  final String artist;
  final String trackName;
  final String? lyrics;
  final String? chordProBody;
  final String source;

  const LyricsFetchResult({
    required this.artist,
    required this.trackName,
    this.lyrics,
    this.chordProBody,
    required this.source,
  });

  bool get hasLyrics => lyrics != null && lyrics!.trim().isNotEmpty;
}

class LyricsChordFetcher {
  static final _noiseRegex = RegExp(
    r'''\((?:official|lyric|lyrics|audio|music|video|mv|hd|4k|visualizer|live|performance|cover|remastered)[^)]*\)|\[(?:official|lyric|lyrics|audio|video|mv|hd|4k)[^\]]*\]''',
    caseSensitive: false,
  );

  static final _channelSuffixRegex = RegExp(
    r'\s*-\s*Topic$|VEVO$|Official$',
    caseSensitive: false,
  );

  static final _featRegex = RegExp(
    r'\s+(?:feat\.?|ft\.?|featuring)\s+.+$',
    caseSensitive: false,
  );

  static (String artist, String trackName) cleanTitle(
    String rawTitle, {
    String? author,
  }) {
    var title = rawTitle.replaceAll(_noiseRegex, ' ').trim();
    // Collapse repeated spaces
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();

    // Remove trailing pipe-separated noise like "| Official Audio"
    final pipeParts = title.split('|').map((e) => e.trim()).toList();
    if (pipeParts.length > 1) {
      title = pipeParts.first;
    }

    final dashParts = title.split(RegExp(r'\s+[-–—]\s+')).map((e) => e.trim()).toList();
    String artist;
    String track;
    if (dashParts.length >= 2) {
      artist = dashParts.first.replaceAll(_channelSuffixRegex, '').trim();
      track = dashParts.sublist(1).join(' - ').trim();
    } else {
      track = dashParts.first.trim();
      artist = (author ?? '').replaceAll(_channelSuffixRegex, '').trim();
    }

    // Strip feat. from track name for cleaner search, but keep original if short
    final cleanedTrack = track.replaceAll(_featRegex, '').trim();
    if (cleanedTrack.isNotEmpty) track = cleanedTrack;
    if (artist.isEmpty) artist = 'Unknown Artist';
    if (track.isEmpty) track = title;

    return (artist, track);
  }

  /// Fetches lyrics from LRCLIB. Returns null if not found.
  static Future<LyricsFetchResult?> fetchForYoutube({
    required String rawTitle,
    String? author,
    String? videoId,
    String key = 'C',
  }) async {
    final (artist, track) = cleanTitle(rawTitle, author: author);

    final queries = <String>[
      '$artist $track',
      track,
      '$track $artist',
    ];

    for (final q in queries) {
      try {
        final uri = Uri.parse('https://lrclib.net/api/search').replace(
          queryParameters: {'q': q},
        );
        final resp = await http.get(
          uri,
          headers: const {
            'User-Agent': 'GitaraOkay/1.0.0 (https://github.com/lunageralddlsjbc-prog/gitarokay)',
            'Accept': 'application/json',
          },
        ).timeout(const Duration(seconds: 6));

        if (resp.statusCode != 200) continue;
        final data = jsonDecode(resp.body);
        if (data is! List || data.isEmpty) continue;

        String? plain;
        for (final item in data) {
          if (item is! Map) continue;
          if (item['instrumental'] == true) continue;
          final p = item['plainLyrics']?.toString();
          final s = item['syncedLyrics']?.toString();
          if (p != null && p.trim().isNotEmpty) {
            plain = p.trim();
            break;
          }
          if (s != null && s.trim().isNotEmpty) {
            plain = _stripLrcTimestamps(s);
            if (plain.trim().isNotEmpty) break;
          }
        }

        if (plain == null || plain.trim().isEmpty) continue;

        final body = _buildChordProBody(
          lyrics: plain,
          key: key,
        );

        return LyricsFetchResult(
          artist: artist,
          trackName: track,
          lyrics: plain,
          chordProBody: body,
          source: 'LRCLIB',
        );
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// Also tries captions from Invidious if LRCLIB fails.
  static Future<LyricsFetchResult?> fetchWithFallback({
    required String rawTitle,
    String? author,
    String? videoId,
    String key = 'C',
    Future<String?> Function(String videoId)? captionsFetcher,
  }) async {
    final lrclib = await fetchForYoutube(
      rawTitle: rawTitle,
      author: author,
      videoId: videoId,
      key: key,
    );
    if (lrclib != null && lrclib.hasLyrics) return lrclib;

    if (videoId != null && videoId.isNotEmpty && captionsFetcher != null) {
      try {
        final caps = await captionsFetcher(videoId);
        if (caps != null && caps.trim().isNotEmpty) {
          final (artist, track) = cleanTitle(rawTitle, author: author);
          final body = _buildChordProBody(lyrics: caps, key: key);
          return LyricsFetchResult(
            artist: artist,
            trackName: track,
            lyrics: caps,
            chordProBody: body,
            source: 'YouTube Captions',
          );
        }
      } catch (_) {}
    }
    return null;
  }

  static String _stripLrcTimestamps(String synced) {
    final lines = <String>[];
    String? lastLine;
    final tsRegex = RegExp(r'\[\d{1,2}:\d{2}(?:\.\d{1,3})?\]');
    for (final raw in synced.split('\n')) {
      final cleaned = raw.replaceAll(tsRegex, '').trim();
      if (cleaned.isEmpty) continue;
      if (cleaned == lastLine) continue;
      lines.add(cleaned);
      lastLine = cleaned;
    }
    return lines.join('\n');
  }

  static List<String> chordsForKey(String key) {
    final normalized = key.replaceAll('m', '').trim();
    switch (normalized) {
      case 'C':
        return ['C', 'G', 'Am', 'F'];
      case 'C#':
      case 'Db':
        return ['C#', 'G#', 'A#m', 'F#'];
      case 'D':
        return ['D', 'A', 'Bm', 'G'];
      case 'Eb':
      case 'D#':
        return ['Eb', 'Bb', 'Cm', 'Ab'];
      case 'E':
        return ['E', 'B', 'C#m', 'A'];
      case 'F':
        return ['F', 'C', 'Dm', 'Bb'];
      case 'F#':
      case 'Gb':
        return ['F#', 'C#', 'D#m', 'B'];
      case 'G':
        return ['G', 'D', 'Em', 'C'];
      case 'Ab':
      case 'G#':
        return ['Ab', 'Eb', 'Fm', 'Db'];
      case 'A':
        return ['A', 'E', 'F#m', 'D'];
      case 'Bb':
      case 'A#':
        return ['Bb', 'F', 'Gm', 'Eb'];
      case 'B':
        return ['B', 'F#', 'G#m', 'E'];
      default:
        return ['C', 'G', 'Am', 'F'];
    }
  }

  static String _buildChordProBody({
    required String lyrics,
    required String key,
  }) {
    final chordCycle = chordsForKey(key);
    final rawLines = lyrics.split('\n');
    final out = <String>[];

    int stanzaIndex = 0;
    int chordIndex = 0;
    bool inStanza = false;

    final sectionNames = ['Verse', 'Chorus', 'Verse 2', 'Bridge'];

    for (final line in rawLines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        if (inStanza) {
          out.add('');
          inStanza = false;
        }
        continue;
      }

      if (!inStanza) {
        final secName = sectionNames[stanzaIndex % sectionNames.length];
        out.add('{comment: $secName}');
        stanzaIndex++;
        inStanza = true;
      }

      // Already has chord brackets? keep as-is
      if (RegExp(r'\[[A-G]').hasMatch(trimmed)) {
        out.add(trimmed);
      } else {
        final chord = chordCycle[chordIndex % chordCycle.length];
        chordIndex++;
        out.add('[$chord]$trimmed');
      }
    }

    return out.join('\n').trim();
  }

  /// Fallback ready-to-tap timeline template.
  static String fallbackTimelineBody({required String key}) {
    return '''{comment: Timeline}
[00:00]${key == 'Am' || key == 'Em' ? key : key}  [00:05]C  [00:10]G
''';
  }
}
