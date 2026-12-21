import 'dart:convert';
import 'package:http/http.dart' as http;

class YoutubeSearchResult {
  final String videoId;
  final String title;
  final String author;

  const YoutubeSearchResult({
    required this.videoId,
    required this.title,
    required this.author,
  });

  String get thumbnailUrl => 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';

  factory YoutubeSearchResult.fromJson(Map<String, dynamic> json) {
    return YoutubeSearchResult(
      videoId: json['videoId']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Untitled',
      author: json['author']?.toString() ?? '',
    );
  }
}

class YoutubeSearchService {
  static const _instances = [
    'https://yewtu.be',
    'https://invidious.nerdvpn.de',
    'https://inv.nadeko.net',
    'https://invidious.privacyredirect.com',
    'https://iv.datura.network',
  ];

  static Future<List<YoutubeSearchResult>> search(String query) async {
    if (query.trim().isEmpty) return [];

    for (final instance in _instances) {
      try {
        final uri = Uri.parse('$instance/api/v1/search').replace(
          queryParameters: {
            'q': query,
            'type': 'video',
            'sort_by': 'relevance',
          },
        );
        final response =
            await http.get(uri).timeout(const Duration(seconds: 4));
        if (response.statusCode != 200) continue;

        final data = jsonDecode(response.body);
        if (data is! List) continue;

        final results = data
            .where((e) => e is Map && e['videoId'] != null)
            .map((e) =>
                YoutubeSearchResult.fromJson(e as Map<String, dynamic>))
            .where((r) => r.videoId.isNotEmpty)
            .take(10)
            .toList();
        if (results.isNotEmpty) return results;
      } catch (_) {
        continue;
      }
    }
    return [];
  }

  /// Fetches public YouTube closed captions (VTT) via Invidious.
  /// Returns plain text lyrics, or null if captions are unavailable.
  static Future<String?> fetchCaptions(String videoId) async {
    if (videoId.isEmpty) return null;

    for (final instance in _instances) {
      try {
        final listUri = Uri.parse('$instance/api/v1/captions/$videoId');
        final listResp =
            await http.get(listUri).timeout(const Duration(seconds: 4));
        if (listResp.statusCode != 200) continue;

        final listData = jsonDecode(listResp.body);
        List<dynamic>? captions;
        if (listData is Map && listData['captions'] is List) {
          captions = listData['captions'] as List;
        } else if (listData is List) {
          captions = listData;
        }
        if (captions == null || captions.isEmpty) continue;

        String? chosenLabel;
        for (final c in captions) {
          if (c is Map) {
            final lang = c['language_code']?.toString().toLowerCase() ?? '';
            if (lang.startsWith('en')) {
              chosenLabel = c['label']?.toString();
              break;
            }
          }
        }
        if (chosenLabel == null && captions.first is Map) {
          chosenLabel = (captions.first as Map)['label']?.toString();
        }
        if (chosenLabel == null || chosenLabel.isEmpty) continue;

        final capUri = Uri.parse(
            '$instance/api/v1/captions/$videoId?label=${Uri.encodeComponent(chosenLabel)}');
        final capResp =
            await http.get(capUri).timeout(const Duration(seconds: 6));
        if (capResp.statusCode != 200) continue;

        final parsed = _parseVtt(capResp.body);
        if (parsed.trim().isNotEmpty) return parsed;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  static String _parseVtt(String vtt) {
    final lines = vtt.split('\n');
    final out = <String>[];
    bool inCaption = false;
    final buffer = StringBuffer();

    void flush() {
      if (buffer.isEmpty) return;
      final clean = buffer
          .toString()
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .replaceAll(RegExp(r'\{[^}]*\}'), '')
          .trim();
      if (clean.isNotEmpty) out.add(clean);
      buffer.clear();
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.contains('-->')) {
        flush();
        inCaption = true;
        continue;
      }
      if (trimmed.startsWith('WEBVTT') ||
          trimmed.startsWith('Kind:') ||
          trimmed.startsWith('Language:') ||
          trimmed.startsWith('NOTE') ||
          trimmed.startsWith('STYLE') ||
          RegExp(r'^\d+$').hasMatch(trimmed) ||
          trimmed.isEmpty) {
        continue;
      }
      if (inCaption) {
        if (buffer.isNotEmpty) buffer.write(' ');
        buffer.write(trimmed);
      }
    }
    flush();

    return out.join('\n');
  }
}
