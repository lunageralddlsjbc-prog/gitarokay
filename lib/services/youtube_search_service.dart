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
}
