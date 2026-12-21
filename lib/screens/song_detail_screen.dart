import 'dart:async';
import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/chord_database.dart';
import '../services/chordpro_parser.dart';
import '../services/song_repository.dart';
import '../services/transposer.dart';
import '../widgets/chord_diagram_dialog.dart';
import 'editor_screen.dart';

class SongDetailScreen extends StatefulWidget {
  final Song song;
  final SongRepository repository;

  const SongDetailScreen({
    super.key,
    required this.song,
    required this.repository,
  });

  @override
  State<SongDetailScreen> createState() => _SongDetailScreenState();
}

class _SongDetailScreenState extends State<SongDetailScreen> {
  late ParsedSong _parsed;
  int _transpose = 0;
  double _autoScrollSpeed = 0;
  bool _isScrolling = false;
  Timer? _scrollTimer;
  final ScrollController _scrollController = ScrollController();
  bool _chordsLoaded = false;

  @override
  void initState() {
    super.initState();
    _parsed = ChordProParser.parse(widget.song.content);
    _loadChords();
  }

  Future<void> _loadChords() async {
    await ChordDatabase.ensureLoaded();
    if (mounted) setState(() => _chordsLoaded = true);
  }

  @override
  void dispose() {
    _scrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleScroll() {
    setState(() {
      _isScrolling = !_isScrolling;
      if (_isScrolling) {
        _startScroll();
      } else {
        _scrollTimer?.cancel();
      }
    });
  }

  void _startScroll() {
    _scrollTimer?.cancel();
    _scrollTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      if (_scrollController.offset >= max) return;
      _scrollController.jumpTo(
        (_scrollController.offset + _autoScrollSpeed).clamp(0.0, max),
      );
    });
  }

  ParsedSong _transposedSong() {
    if (_transpose == 0) return _parsed;
    return ParsedSong(
      title: _parsed.title,
      artist: _parsed.artist,
      key: Transposer.transposeKey(_parsed.key, _transpose),
      capo: _parsed.capo,
      tempo: _parsed.tempo,
      youtube: _parsed.youtube,
      localAudio: _parsed.localAudio,
      mode: _parsed.mode,
      sections: _parsed.sections.map((section) {
        return ParsedSection(
          name: section.name,
          lines: section.lines.map((line) {
            return ParsedLine(
              text: line.text,
              chords: line.chords.map((c) {
                return ParsedChord(
                  name: Transposer.transposeChord(c.name, _transpose),
                  position: c.position,
                );
              }).toList(),
            );
          }).toList(),
        );
      }).toList(),
      timelineChords: _parsed.timelineChords.map((t) {
        return TimelineChord(
          timestamp: t.timestamp,
          name: Transposer.transposeChord(t.name, _transpose),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final song = _transposedSong();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.song.title.isEmpty ? 'Untitled' : widget.song.title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            Text(
              _subtitle(song),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => EditorScreen(
                    repository: widget.repository,
                    existing: widget.song,
                  ),
                ),
              );
              if (mounted) setState(() {
                _parsed = ChordProParser.parse(widget.song.content);
              });
            },
            icon: const Icon(Icons.edit),
          ),
        ],
      ),
      body: Column(
        children: [
          _transposeBar(),
          _scrollBar(),
          Expanded(
            child: _chordsLoaded
                ? SingleChildScrollView(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    child: song.mode == ParseMode.timeline
                        ? _timelineView(song)
                        : _lyricView(song),
                  )
                : const Center(child: CircularProgressIndicator()),
          ),
        ],
      ),
    );
  }

  String _subtitle(ParsedSong song) {
    final parts = <String>[];
    if (widget.song.artist.isNotEmpty) parts.add(widget.song.artist);
    parts.add('Key: ${song.key}');
    if (widget.song.capo > 0) parts.add('Capo: ${widget.song.capo}');
    return parts.join('  ·  ');
  }

  Widget _transposeBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          TextButton(
            onPressed: () => setState(() => _transpose--),
            child: const Text('−'),
          ),
          Text(
            'Transpose: ${_transpose >= 0 ? '+' : ''}$_transpose',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          TextButton(
            onPressed: () => setState(() => _transpose++),
            child: const Text('+'),
          ),
          TextButton(
            onPressed: () => setState(() => _transpose = 0),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
  }

  Widget _scrollBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          IconButton(
            onPressed: _toggleScroll,
            icon: Icon(_isScrolling ? Icons.pause : Icons.play_arrow),
          ),
          const Text('Speed'),
          Expanded(
            child: Slider(
              value: _autoScrollSpeed,
              min: 0,
              max: 5,
              onChanged: (v) {
                setState(() => _autoScrollSpeed = v);
                if (_isScrolling && v > 0) _startScroll();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _lyricView(ParsedSong song) {
    final children = <Widget>[];
    for (final section in song.sections) {
      if (section.name.isNotEmpty) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(
            section.name,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
          ),
        ));
      }
      for (final line in section.lines) {
        children.add(_lyricLine(line));
        children.add(const SizedBox(height: 8));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  Widget _lyricLine(ParsedLine line) {
    if (line.text.trim().isEmpty && line.chords.isEmpty) {
      return const SizedBox(height: 8);
    }

    final segments = <_Segment>[];
    if (line.chords.isEmpty) {
      segments.add(_Segment(chord: null, text: line.text));
    } else {
      final sorted = List<ParsedChord>.from(line.chords)
        ..sort((a, b) => a.position.compareTo(b.position));
      var pos = 0;
      for (var i = 0; i < sorted.length; i++) {
        final chord = sorted[i];
        final cPos = chord.position.clamp(0, line.text.length);
        if (cPos > pos) {
          segments.add(_Segment(
            chord: null,
            text: line.text.substring(pos, cPos),
          ));
          pos = cPos;
        }
        final nextPos = i < sorted.length - 1
            ? sorted[i + 1].position.clamp(pos, line.text.length)
            : line.text.length;
        segments.add(_Segment(
          chord: chord.name,
          text: line.text.substring(pos, nextPos),
        ));
        pos = nextPos;
      }
      if (segments.isEmpty) {
        segments.add(_Segment(chord: null, text: line.text));
      }
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: segments.map((seg) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: seg.chord == null
                  ? null
                  : () => _onChordTap(seg.chord!),
              child: Text(
                seg.chord ?? ' ',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: seg.chord != null
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ),
            Text(
              seg.text.isEmpty ? ' ' : seg.text,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _timelineView(ParsedSong song) {
    return Column(
      children: song.timelineChords.map((chord) {
        return GestureDetector(
          onTap: () => _onChordTap(chord.name),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 72,
                  child: Text(
                    chord.timestamp,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
                const SizedBox(width: 16),
                Text(
                  chord.name,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  void _onChordTap(String chordName) {
    final position = ChordDatabase.lookup(chordName);
    showChordDiagramDialog(
      context,
      chordName: chordName,
      position: position,
    );
  }
}

class _Segment {
  final String? chord;
  final String text;
  _Segment({this.chord, required this.text});
}
