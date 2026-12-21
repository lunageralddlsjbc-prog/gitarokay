import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

class ChordPosition {
  final List<int> frets;
  final List<int> fingers;
  final int baseFret;
  final List<ChordPosition> alternates;

  ChordPosition({
    required this.frets,
    this.fingers = const [],
    this.baseFret = 1,
    this.alternates = const [],
  });

  factory ChordPosition.fromJson(Map<String, dynamic> json) {
    return ChordPosition(
      frets: (json['frets'] as List).map((e) => e as int).toList(),
      fingers:
          (json['fingers'] as List?)?.map((e) => e as int).toList() ?? [],
      baseFret: json['baseFret'] as int? ?? 1,
      alternates: (json['alternates'] as List?)
              ?.map((e) => ChordPosition.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );
  }
}

class ChordDatabase {
  static Map<String, Map<String, ChordPosition>>? _cache;

  static Future<void> ensureLoaded() async {
    if (_cache != null) return;
    final raw = await rootBundle.loadString('assets/chords_db.json');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final chords = decoded['chords'] as Map<String, dynamic>;
    final result = <String, Map<String, ChordPosition>>{};
    for (final rootEntry in chords.entries) {
      final qualities = rootEntry.value as Map<String, dynamic>;
      final qualityMap = <String, ChordPosition>{};
      for (final q in qualities.entries) {
        qualityMap[q.key] =
            ChordPosition.fromJson(q.value as Map<String, dynamic>);
      }
      result[rootEntry.key] = qualityMap;
    }
    _cache = result;
  }

  static ChordPosition? lookup(String chordName) {
    final db = _cache;
    if (db == null) return null;

    final mainChord = chordName.split('/').first;
    final parsed = _parseChordName(mainChord);
    final normalizedRoot = _normalizeRoot(parsed.$1);
    return db[normalizedRoot]?[parsed.$2];
  }

  static String _normalizeRoot(String root) {
    switch (root) {
      case 'D#':
        return 'Eb';
      case 'G#':
        return 'Ab';
      case 'A#':
        return 'Bb';
      case 'Db':
        return 'C#';
      case 'Gb':
        return 'F#';
      default:
        return root;
    }
  }

  static (String, String) _parseChordName(String name) {
    const roots = [
      'C#', 'D#', 'F#', 'G#', 'A#',
      'Db', 'Eb', 'Gb', 'Ab', 'Bb',
      'C', 'D', 'E', 'F', 'G', 'A', 'B',
    ];
    String root = 'C';
    for (final r in roots) {
      if (name.startsWith(r)) {
        root = r;
        break;
      }
    }
    final remainder = name.substring(root.length);
    String quality;
    switch (remainder) {
      case '':
      case 'maj':
      case 'M':
        quality = 'major';
        break;
      case 'm':
      case 'min':
      case '-':
        quality = 'minor';
        break;
      case '7':
        quality = '7';
        break;
      case 'maj7':
      case 'M7':
        quality = 'maj7';
        break;
      case 'm7':
      case 'min7':
        quality = 'm7';
        break;
      case 'sus2':
        quality = 'sus2';
        break;
      case 'sus4':
      case 'sus':
        quality = 'sus4';
        break;
      default:
        quality = 'major';
    }
    return (root, quality);
  }
}
