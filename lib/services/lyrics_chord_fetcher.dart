import 'dart:convert';
import 'package:http/http.dart' as http;
import 'smart_paste_converter.dart';

enum ChordFetchStatus { chordSheet, lyricsOnly, captionsOnly, none }

class ChordFetchResult {
  final String artist;
  final String trackName;
  final String? chordSheetText;
  final String? lyricsOnly;
  final String? key;
  final String source;
  final ChordFetchStatus status;
  final String? notice;

  const ChordFetchResult({
    required this.artist,
    required this.trackName,
    this.chordSheetText,
    this.lyricsOnly,
    this.key,
    required this.source,
    required this.status,
    this.notice,
  });

  bool get hasContent =>
      (chordSheetText != null && chordSheetText!.trim().isNotEmpty) ||
      (lyricsOnly != null && lyricsOnly!.trim().isNotEmpty);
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

  static const _priorityDomains = [
    'ultimate-guitar.com',
    'e-chords.com',
    'chordify.net',
    'songsterr.com',
    'azchords.com',
    'guitartabs.cc',
    'chordsbase.com',
    'chordie.com',
    'guitaretab.com',
    'tabstabs.com',
  ];

  static const _userAgent =
      'Mozilla/5.0 (Linux; Android 10; SM-G975F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  // ---------- PUBLIC ----------

  static (String artist, String trackName) cleanTitle(
    String rawTitle, {
    String? author,
  }) {
    var title = rawTitle.replaceAll(_noiseRegex, ' ').trim();
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();

    final pipeParts = title.split('|').map((e) => e.trim()).toList();
    if (pipeParts.length > 1) {
      title = pipeParts.first;
    }

    final dashParts = title
        .split(RegExp(r'\s+[-–—]\s+'))
        .map((e) => e.trim())
        .toList();

    String artist;
    String track;
    if (dashParts.length >= 2) {
      artist = dashParts.first.replaceAll(_channelSuffixRegex, '').trim();
      track = dashParts.sublist(1).join(' - ').trim();
    } else {
      track = dashParts.first.trim();
      artist = (author ?? '').replaceAll(_channelSuffixRegex, '').trim();
    }

    final cleanedTrack = track.replaceAll(_featRegex, '').trim();
    if (cleanedTrack.isNotEmpty) track = cleanedTrack;
    if (artist.isEmpty) artist = 'Unknown Artist';
    if (track.isEmpty) track = title;

    return (artist, track);
  }

  /// Full automatic flow:
  ///   1) Search DuckDuckGo for a real chord sheet → fetch first valid → convert.
  ///   2) Fall back to LRCLIB lyrics (no fake chords).
  ///   3) Fall back to YouTube captions.
  ///   4) Return null (caller can insert a timeline template).
  static Future<ChordFetchResult?> fetchChordSheetWithFallback({
    required String rawTitle,
    String? author,
    String? videoId,
    Future<String?> Function(String videoId)? captionsFetcher,
  }) async {
    final (artist, track) = cleanTitle(rawTitle, author: author);

    // 1) Real chord sheet
    final chordSheet = await _searchChordSheetOnline(artist, track);
    if (chordSheet != null && chordSheet.trim().isNotEmpty) {
      final chords = SmartPasteConverter.extractAllChords(chordSheet);
      final key = SmartPasteConverter.detectKeyFromChords(chords);
      return ChordFetchResult(
        artist: artist,
        trackName: track,
        chordSheetText: chordSheet,
        key: key,
        source: 'Online chord sheet',
        status: ChordFetchStatus.chordSheet,
      );
    }

    // 2) LRCLIB lyrics
    final lrclib = await _fetchFromLrclib(artist, track);
    if (lrclib != null && lrclib.trim().isNotEmpty) {
      return ChordFetchResult(
        artist: artist,
        trackName: track,
        lyricsOnly: lrclib,
        source: 'LRCLIB',
        status: ChordFetchStatus.lyricsOnly,
        notice: 'No chord sheet found online yet — lyrics loaded.',
      );
    }

    // 3) YouTube captions
    if (videoId != null && videoId.isNotEmpty && captionsFetcher != null) {
      try {
        final caps = await captionsFetcher(videoId);
        if (caps != null && caps.trim().isNotEmpty) {
          return ChordFetchResult(
            artist: artist,
            trackName: track,
            lyricsOnly: caps,
            source: 'YouTube Captions',
            status: ChordFetchStatus.captionsOnly,
            notice: 'No chord sheet found online yet — captions loaded.',
          );
        }
      } catch (_) {}
    }

    return null;
  }

  /// Ready-to-tap timeline template used when nothing could be auto-fetched.
  static String fallbackTimelineBody({required String key}) {
    return '''{comment: Timeline}
[00:00]$key  [00:05]C  [00:10]G
''';
  }

  // ---------- CHORD SHEET SEARCH ----------

  static Future<String?> _searchChordSheetOnline(
      String artist, String track) async {
    final queries = <String>[
      '$artist $track guitar chords',
      '$track chords',
    ];

    for (final q in queries) {
      final urls = await _duckDuckGoSearch(q);
      if (urls.isEmpty) continue;

      // Prioritize known chord sites
      urls.sort((a, b) {
        final aIdx = _priorityDomains.indexWhere((d) => a.contains(d));
        final bIdx = _priorityDomains.indexWhere((d) => b.contains(d));
        if (aIdx == -1 && bIdx == -1) return 0;
        if (aIdx == -1) return 1;
        if (bIdx == -1) return -1;
        return aIdx.compareTo(bIdx);
      });

      // Try up to 3 URLs
      for (var i = 0; i < urls.length && i < 3; i++) {
        try {
          final text = await _fetchChordSheetFromUrl(urls[i]);
          if (text != null && text.trim().isNotEmpty) {
            return text;
          }
        } catch (_) {
          continue;
        }
      }
    }
    return null;
  }

  static Future<List<String>> _duckDuckGoSearch(String query) async {
    final urls = <String>[];
    const endpoints = [
      'https://html.duckduckgo.com/html/',
      'https://lite.duckduckgo.com/lite/',
    ];

    for (final endpoint in endpoints) {
      try {
        final uri = Uri.parse(endpoint).replace(queryParameters: {'q': query});
        final resp = await http.get(uri, headers: {
          'User-Agent': _userAgent,
          'Accept': 'text/html,application/xhtml+xml',
          'Accept-Language': 'en-US,en;q=0.9',
        }).timeout(const Duration(seconds: 8));

        if (resp.statusCode != 200) continue;

        final html = resp.body;
        final found = <String>[];

        // DDG redirect URLs
        final redirectRegex = RegExp(
          r'href="(?:https?:)?//duckduckgo\.com/l/\?uddg=([^&"]+)',
        );
        for (final m in redirectRegex.allMatches(html)) {
          try {
            final decoded = Uri.decodeComponent(m.group(1)!);
            if (decoded.startsWith('http')) found.add(decoded);
          } catch (_) {}
        }

        // Direct result links
        final directRegex = RegExp(
          r'<a[^>]+class="[^"]*result__a[^"]*"[^>]+href="(https?://[^"]+)"',
        );
        for (final m in directRegex.allMatches(html)) {
          try {
            found.add(m.group(1)!);
          } catch (_) {}
        }

        if (found.isNotEmpty) {
          urls.addAll(found);
          break;
        }
      } catch (_) {
        continue;
      }
    }

    return urls.toSet().toList();
  }

  static Future<String?> _fetchChordSheetFromUrl(String url) async {
    try {
      final resp = await http.get(Uri.parse(url), headers: {
        'User-Agent': _userAgent,
        'Accept': 'text/html,application/xhtml+xml',
      }).timeout(const Duration(seconds: 8));

      if (resp.statusCode != 200) return null;

      String? rawText;
      if (url.contains('ultimate-guitar.com')) {
        rawText = _extractUltimateGuitar(resp.body);
      }
      rawText ??= SmartPasteConverter.extractChordSheetFromHtml(resp.body);

      if (rawText == null || rawText.trim().isEmpty) return null;

      final score = SmartPasteConverter.scoreChordSheet(rawText);
      if (score < 3) return null;

      final converted = SmartPasteConverter.convert(rawText);
      return (converted ?? rawText).trim();
    } catch (_) {
      return null;
    }
  }

  static String? _extractUltimateGuitar(String html) {
    try {
      final match = RegExp(r'data-content="([^"]+)"').firstMatch(html);
      if (match == null) return null;

      final decoded = _decodeHtmlEntities(match.group(1)!);
      final json = jsonDecode(decoded);
      if (json is! Map) return null;

      final store = json['store'];
      if (store is! Map) return null;
      final page = store['page'];
      if (page is! Map) return null;
      final data = page['data'];
      if (data is! Map) return null;

      final tabView = data['tab_view'];
      if (tabView is Map) {
        final wikiTab = tabView['wiki_tab'];
        if (wikiTab is Map) {
          final content = wikiTab['content']?.toString();
          if (content != null && content.trim().isNotEmpty) {
            final stripped = _decodeHtmlEntities(
              content.replaceAll(RegExp(r'<[^>]+>'), ''),
            );
            if (stripped.trim().isNotEmpty) return stripped;
          }
        }
      }

      // Alternate path: data.tab.content
      final tab = data['tab'];
      if (tab is Map) {
        final content = tab['content']?.toString();
        if (content != null && content.trim().isNotEmpty) {
          final stripped = _decodeHtmlEntities(
            content.replaceAll(RegExp(r'<[^>]+>'), ''),
          );
          if (stripped.trim().isNotEmpty) return stripped;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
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

  // ---------- LRCLIB FALLBACK ----------

  static Future<String?> _fetchFromLrclib(String artist, String track) async {
    final queries = <String>[
      '$artist $track',
      track,
      '$track $artist',
    ];

    for (final q in queries) {
      try {
        final uri = Uri.parse('https://lrclib.net/api/search')
            .replace(queryParameters: {'q': q});
        final resp = await http.get(
          uri,
          headers: const {
            'User-Agent':
                'GitaraOkay/1.0.0 (https://github.com/lunageralddlsjbc-prog/gitarokay)',
            'Accept': 'application/json',
          },
        ).timeout(const Duration(seconds: 6));

        if (resp.statusCode != 200) continue;
        final data = jsonDecode(resp.body);
        if (data is! List || data.isEmpty) continue;

        for (final item in data) {
          if (item is! Map) continue;
          if (item['instrumental'] == true) continue;
          final p = item['plainLyrics']?.toString();
          final s = item['syncedLyrics']?.toString();
          if (p != null && p.trim().isNotEmpty) {
            return p.trim();
          }
          if (s != null && s.trim().isNotEmpty) {
            final stripped = _stripLrcTimestamps(s);
            if (stripped.trim().isNotEmpty) return stripped;
          }
        }
      } catch (_) {
        continue;
      }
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
}
