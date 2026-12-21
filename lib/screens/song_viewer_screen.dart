import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/song.dart';
import '../providers/settings_provider.dart';
import '../services/chord_database.dart';
import '../services/chordpro_parser.dart';
import '../services/song_repository.dart';
import '../services/transposer.dart';
import '../widgets/chord_diagram_dialog.dart';
import 'editor_screen.dart';

class SongViewerScreen extends StatefulWidget {
  final Song song;
  final SongRepository repository;

  const SongViewerScreen({
    super.key,
    required this.song,
    required this.repository,
  });

  @override
  State<SongViewerScreen> createState() => _SongViewerScreenState();
}

class _SongViewerScreenState extends State<SongViewerScreen> {
  late Song _song;
  late ParsedSong _parsed;
  int _transpose = 0;
  bool _dbLoaded = false;

  // Auto-scroll state
  bool _autoScrollEnabled = false;
  double _autoScrollSpeed = 1.0; // 0.5x to 3.0x
  Timer? _autoScrollTimer;
  Timer? _resumeTimer;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _song = widget.song;
    _parsed = ChordProParser.parse(_song.content);
    _loadDatabase();
  }

  Future<void> _loadDatabase() async {
    await ChordDatabase.ensureLoaded();
    if (mounted) setState(() => _dbLoaded = true);
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _resumeTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleAutoScroll() {
    setState(() {
      _autoScrollEnabled = !_autoScrollEnabled;
      if (_autoScrollEnabled) {
        _startAutoScrollTimer();
      } else {
        _autoScrollTimer?.cancel();
        _resumeTimer?.cancel();
      }
    });
  }

  void _startAutoScrollTimer() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer =
        Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      final current = _scrollController.offset;
      if (current >= max) {
        _autoScrollTimer?.cancel();
        if (mounted) setState(() => _autoScrollEnabled = false);
        return;
      }
      final delta = _autoScrollSpeed * 0.6;
      _scrollController.jumpTo((current + delta).clamp(0.0, max));
    });
  }

  void _pauseForTouch() {
    if (!_autoScrollEnabled) return;
    _autoScrollTimer?.cancel();
    _resumeTimer?.cancel();
  }

  void _scheduleResume() {
    if (!_autoScrollEnabled) return;
    _resumeTimer?.cancel();
    _resumeTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted && _autoScrollEnabled) {
        _startAutoScrollTimer();
      }
    });
  }

  Future<void> _editSong() async {
    final wasEnabled = _autoScrollEnabled;
    _autoScrollTimer?.cancel();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          repository: widget.repository,
          existing: _song,
        ),
      ),
    );
    final updated = await widget.repository.getById(_song.id);
    if (mounted) {
      setState(() {
        if (updated != null) {
          _song = updated;
          _parsed = ChordProParser.parse(updated.content);
        }
        _autoScrollEnabled = wasEnabled && _transpose == 0 ? wasEnabled : false;
      });
      if (_autoScrollEnabled) _startAutoScrollTimer();
    }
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
    final settings = context.watch<SettingsProvider>();
    final song = _transposedSong();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _song.title.isEmpty ? 'Untitled' : _song.title,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Row(
              children: [
                if (_song.artist.isNotEmpty) ...[
                  Flexible(
                    child: Text(
                      _song.artist,
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                _badge(theme, 'Key: ${song.key}'),
                if (_song.capo > 0) ...[
                  const SizedBox(width: 4),
                  _badge(theme, 'Capo ${_song.capo}'),
                ],
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: _editSong,
            tooltip: 'Edit',
          ),
        ],
      ),
      body: Column(
        children: [
          _toolbar(settings, theme),
          if (_autoScrollEnabled) _speedSlider(theme),
          Expanded(
            child: _dbLoaded
                ? NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification is ScrollStartNotification) {
                        if (notification.dragDetails != null) {
                          _pauseForTouch();
                        }
                      } else if (notification is ScrollEndNotification) {
                        _scheduleResume();
                      }
                      return false;
                    },
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      child: song.mode == ParseMode.timeline
                          ? _timelineView(song, settings, theme)
                          : _lyricView(song, settings, theme),
                    ),
                  )
                : const Center(child: CircularProgressIndicator()),
          ),
        ],
      ),
    );
  }

  Widget _badge(ThemeData theme, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          color: theme.colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _toolbar(SettingsProvider settings, ThemeData theme) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.remove),
            onPressed: () => setState(() => _transpose--),
            tooltip: 'Transpose -1',
            visualDensity: VisualDensity.compact,
          ),
          Text(
            '${_transpose >= 0 ? '+' : ''}$_transpose',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => setState(() => _transpose++),
            tooltip: 'Transpose +1',
            visualDensity: VisualDensity.compact,
          ),
          TextButton(
            onPressed: () => setState(() => _transpose = 0),
            child: const Text('Reset'),
          ),
          const VerticalDivider(width: 16),
          IconButton(
            icon: const Icon(Icons.text_decrease),
            onPressed: () =>
                settings.setFontSize(settings.fontSize - 1),
            tooltip: 'Smaller text',
            visualDensity: VisualDensity.compact,
          ),
          Text(
            '${settings.fontSize.toStringAsFixed(0)}pt',
            style: const TextStyle(fontSize: 12),
          ),
          IconButton(
            icon: const Icon(Icons.text_increase),
            onPressed: () =>
                settings.setFontSize(settings.fontSize + 1),
            tooltip: 'Larger text',
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            icon: const Icon(Icons.palette),
            onPressed: settings.cycleChordColor,
            tooltip: 'Chord color',
            visualDensity: VisualDensity.compact,
            color: settings.chordColor,
          ),
          IconButton(
            icon: Icon(_autoScrollEnabled
                ? Icons.pause_circle
                : Icons.play_circle),
            onPressed: _toggleAutoScroll,
            tooltip:
                _autoScrollEnabled ? 'Pause auto-scroll' : 'Start auto-scroll',
            visualDensity: VisualDensity.compact,
            color: theme.colorScheme.primary,
          ),
        ],
      ),
    );
  }

  Widget _speedSlider(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          const Text('Speed', style: TextStyle(fontSize: 12)),
          Expanded(
            child: Slider(
              value: _autoScrollSpeed,
              min: 0.5,
              max: 3.0,
              divisions: 5,
              label: '${_autoScrollSpeed.toStringAsFixed(1)}x',
              onChanged: (v) {
                setState(() => _autoScrollSpeed = v);
                if (_autoScrollEnabled) _startAutoScrollTimer();
              },
            ),
          ),
          Text('${_autoScrollSpeed.toStringAsFixed(1)}x',
              style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  Widget _lyricView(
      ParsedSong song, SettingsProvider settings, ThemeData theme) {
    final children = <Widget>[];
    for (final section in song.sections) {
      if (section.name.isNotEmpty) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 8),
          child: Text(
            section.name,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ));
      }
      for (final line in section.lines) {
        children.add(_lyricLine(line, settings, theme));
        children.add(const SizedBox(height: 12));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  Widget _lyricLine(
      ParsedLine line, SettingsProvider settings, ThemeData theme) {
    final fontSize = settings.fontSize;
    if (line.text.trim().isEmpty && line.chords.isEmpty) {
      return const SizedBox(height: 12);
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
        return Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: seg.chord == null
                    ? null
                    : () => _onChordTap(seg.chord!),
                child: Text(
                  seg.chord ?? ' ',
                  style: TextStyle(
                    color: seg.chord != null
                        ? settings.chordColor
                        : Colors.transparent,
                    fontWeight: FontWeight.bold,
                    fontSize: fontSize * 0.9,
                  ),
                ),
              ),
              Text(
                seg.text.isEmpty ? ' ' : seg.text,
                style: TextStyle(fontSize: fontSize),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _timelineView(
      ParsedSong song, SettingsProvider settings, ThemeData theme) {
    final fontSize = settings.fontSize;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: song.timelineChords.map((chord) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Text(
                  chord.timestamp,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: fontSize * 0.85,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              GestureDetector(
                onTap: () => _onChordTap(chord.name),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceVariant,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    chord.name,
                    style: TextStyle(
                      fontSize: fontSize * 1.3,
                      fontWeight: FontWeight.bold,
                      color: settings.chordColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  void _onChordTap(String chordName) {
    final position = ChordDatabase.lookup(chordName);
    final settings = context.read<SettingsProvider>();
    showChordDiagramDialog(
      context,
      chordName: chordName,
      position: position,
      accentColor: settings.chordColor,
    );
  }
}

class _Segment {
  final String? chord;
  final String text;
  _Segment({this.chord, required this.text});
}
