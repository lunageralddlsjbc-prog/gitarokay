String? extractYoutubeVideoId(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  final bareId = RegExp(r'^[A-Za-z0-9_-]{11}$');
  if (bareId.hasMatch(trimmed)) return trimmed;

  final patterns = [
    RegExp(r'[?&]v=([A-Za-z0-9_-]{11})'),
    RegExp(r'youtu\.be/([A-Za-z0-9_-]{11})'),
    RegExp(r'youtube\.com/shorts/([A-Za-z0-9_-]{11})'),
    RegExp(r'youtube\.com/embed/([A-Za-z0-9_-]{11})'),
    RegExp(r'music\.youtube\.com/watch\?v=([A-Za-z0-9_-]{11})'),
  ];
  for (final p in patterns) {
    final m = p.firstMatch(trimmed);
    if (m != null) return m.group(1);
  }
  return null;
}

int timestampToSeconds(String timestamp) {
  final parts = timestamp.split(':').map(int.tryParse).toList();
  if (parts.any((p) => p == null)) return 0;
  if (parts.length == 2) return (parts[0]! * 60) + parts[1]!;
  if (parts.length == 3) return (parts[0]! * 3600) + (parts[1]! * 60) + parts[2]!;
  return 0;
}

String formatSeconds(int totalSeconds) {
  final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
  final s = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}
