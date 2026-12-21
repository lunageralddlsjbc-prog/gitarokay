import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/song.dart';
import '../providers/settings_provider.dart';
import '../services/background_chord_scraper.dart';
import '../services/chord_database.dart';
import '../services/chordpro_parser.dart';
import '../services/lyrics_chord_fetcher.dart';
import '../services/smart_paste_converter.dart';
import '../services/song_repository.dart';
import '../services/transposer.dart';
import '../services/youtube_search_service.dart';
import '../services/youtube_utils.dart';
import '../widgets/chord_diagram_dialog.dart';
import '../widgets/chord_recorder_panel.dart';
import '../widgets/youtube_player_bar.dart';
import '../widgets/audio_player_bar.dart';
import 'editor_screen.dart';

class SongViewerScreen extends StatefulWidget {
  final Song song;
  final SongRepository repository;
  final bool autoStartRecorder;

  const SongViewerScreen({
    super.key,
    required this.song,
    required this.repository,
    this.autoStartRecorder = false,
  });

  @override
  State<SongViewerScreen> createState() => _SongViewerScreenState();
}

class _SongViewerScreenState extends State<SongViewerScreen> {
  late Song _song;
  late ParsedSong _parsed;
  int _transpose = 0;
  bool _dbLoaded = false;
  bool _fetchingLyrics = false;

  bool _autoScrollEnabled = false;
  double _autoScrollSpeed = 1.0;
  Timer? _autoScrollTimer;
  Timer? _resumeTimer;
  final ScrollController _scrollController = ScrollController();

  int? _activeTimelineIndex;
  final Map<int, GlobalKey> _chordKeys = {};

  String? _youtubeId;
  bool _showYoutube = true;
  bool _showAudio = true;
  String? _localAudioPath;

  bool _recorderMode = false;
  int _currentPlaybackSeconds = 0;
  final List<RecordedChord> _recordedChords = [];

  WebViewController? _scraperController;
  BackgroundChordScraper? _scraper;
  bool _scraperRunning = false;
  bool _scraperAttached = false;

  @override
  void initState() {
    super.initState();
    _song = widget.song;
    _parsed = ChordProParser.parse(_song.content);
    _youtubeId = extractYoutubeVideoId(_song.youtube);
    _localAudioPath = _song.localAudio.isNotEmpty ? _song.localAudio : null;
    if (widget.autoStartRecorder && _isBodyEmpty(_parsed)) {
      _recorderMode = true;
    }
    _loadDatabase();
    _initScraperIfNeeded();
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

  bool _isBodyEmpty(ParsedSong song) {
    if (song.mode == ParseMode.timeline) {
      return song.timelineChords.isEmpty;
    }
    if (song.sections.isEmpty) return true;
    return song.sections.every((section) =>
        section.lines.isEmpty ||
        section.lines.every(
            (line) => line.text.trim().isEmpty && line.chords.isEmpty));
  }

  bool _hasAnyChords(ParsedSong song) {
    if (song.mode == ParseMode.timeline) {
      return song.timelineChords.isNotEmpty;
    }
    return song.sections
        .any((s) => s.lines.any((l) => l.chords.isNotEmpty));
  }

  void _initScraperIfNeeded() {
    if (_hasAnyChords(_parsed)) return;
    final title = _song.title.isNotEmpty ? _song.title : _parsed.title;
    final artist = _song.artist.isNotEmpty ? _song.artist : _parsed.artist;
    if (title.trim().isEmpty && artist.trim().isEmpty) return;

    final controller = WebViewController();
    _scraperController = controller;
    _scraper = BackgroundChordScraper(controller);
    _scraperRunning = true;
    _scraperAttached = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runScraper();
    });
  }

  Future<void> _runScraper() async {
    final scraper = _scraper;
    if (scraper == null) return;
    try {
      await scraper.initialize();
      final title = _song.title.isNotEmpty ? _song.title : _parsed.title;
      final artist = _song.artist.isNotEmpty ? _song.artist : _parsed.artist;
      final outcome = await scraper.fetch(
        artist: artist,
        title: title,
        initialKey: _parsed.key,
      );

      if (!mounted) return;

      if (outcome.success) {
        final key = outcome.key ?? _parsed.key;
        final cleanBody = SmartPasteConverter.stripMetadata(
          outcome.chordProBody!,
        );

        final metaBuffer = StringBuffer();
        metaBuffer.writeln(
            '{title: ${_song.title.isEmpty ? title : _song.title}}');
        metaBuffer.writeln(
            '{artist: ${_song.artist.isEmpty ? artist : _song.artist}}');
        metaBuffer.writeln('{key: $key}');
        if (_song.capo > 0) metaBuffer.writeln('{capo: ${_song.capo}}');
        if (_song.tempo > 0) metaBuffer.writeln('{tempo: ${_song.tempo}}');
        if (_youtubeId != null) metaBuffer.writeln('{youtube: $_youtubeId}');
        if (_localAudioPath != null) {
          metaBuffer.writeln('{local_audio: $_localAudioPath}');
        }
        metaBuffer.writeln();
        metaBuffer.write(cleanBody);

        final updated = _song.copyWith(
          content: metaBuffer.toString(),
          key: key,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        );
        await widget.repository.save(updated);

        if (mounted) {
          setState(() {
            _song = updated;
            _parsed = ChordProParser.parse(updated.content);
            _scraperRunning = false;
            _scraperAttached = false;
            _scraperController = null;
            _scraper = null;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _scraperRunning = false;
            _scraperAttached = false;
            _scraperController = null;
            _scraper = null;
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _scraperRunning = false;
          _scraperAttached = false;
          _scraperController = null;
          _scraper = null;
        });
      }
    }
  }

  Future<void> _autoFetchLyrics() async {
    setState(() => _fetchingLyrics = true);

    final rawTitle = _song.title.isEmpty ? _parsed.title : _song.title;
    final artist = _song.artist.isEmpty ? _parsed.artist : _song.artist;

    final fetch = await LyricsChordFetcher.fetchChordSheetWithFallback(
      rawTitle: rawTitle,
      author: artist,
      videoId: _youtubeId,
      captionsFetcher: YoutubeSearchService.fetchCaptions,
    );

    if (!mounted) return;
    setState(() => _fetchingLyrics = false);

    if (fetch == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No lyrics or chord sheet found online.'),
          ),
        );
      }
      return;
    }

    final key = fetch.key ?? _parsed.key;
    String rawBody = '';
    if (fetch.status == ChordFetchStatus.chordSheet &&
        fetch.chordSheetText != null) {
      rawBody = fetch.chordSheetText!;
    } else if (fetch.lyricsOnly != null) {
      rawBody = fetch.lyricsOnly!;
    }
    final cleanBody = SmartPasteConverter.stripMetadata(rawBody);

    final metaBuffer = StringBuffer();
    metaBuffer
        .writeln('{title: ${_song.title.isEmpty ? fetch.trackName : _song.title}}');
    metaBuffer
        .writeln('{artist: ${_song.artist.isEmpty ? fetch.artist : _song.artist}}');
    metaBuffer.writeln('{key: $key}');
    if (_song.capo > 0) metaBuffer.writeln('{capo: ${_song.capo}}');
    if (_song.tempo > 0) metaBuffer.writeln('{tempo: ${_song.tempo}}');
    if (_youtubeId != null) metaBuffer.writeln('{youtube: $_youtubeId}');
    if (_localAudioPath != null) {
      metaBuffer.writeln('{local_audio: $_localAudioPath}');
    }
    metaBuffer.writeln();
    metaBuffer.write(cleanBody);

    final updated = _song.copyWith(
      content: metaBuffer.toString(),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await widget.repository.save(updated);

    if (!mounted) return;
    setState(() {
      _song = updated;
      _parsed = ChordProParser.parse(updated.content);
    });

    final notice = fetch.notice;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(notice ?? 'Fetched from ${fetch.source}')),
    );
  }

  Future<void> _pasteLyricsFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data == null || data.text == null || data.text!.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clipboard is empty')),
        );
      }
      return;
    }

    final input = data.text!;
    final converted = SmartPasteConverter.convert(input);
    final rawBody = converted ?? input;

    final body = _stripMetadata(rawBody);
    if (body.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nothing to paste after cleaning')),
        );
      }
      return;
    }

    final meta = _extractMetadata(_song.content);
    final updatedContent =
        meta.trim().isEmpty ? body : '${meta.trim()}\n\n$body';

    final updated = _song.copyWith(
      content: updatedContent,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );

    await widget.repository.save(updated);
    if (mounted) {
      setState(() {
        _song = updated;
        _parsed = ChordProParser.parse(updated.content);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(converted != null
              ? 'Pasted & converted to ChordPro'
              : 'Pasted into song'),
        ),
      );
    }
  }

  String _extractMetadata(String content) {
    final metaLines = <String>[];
    for (final line in content.split('\n')) {
      final t = line.trim();
      if (t.startsWith('{') && t.endsWith('}')) {
        final inner = t.substring(1, t.length - 1).trim();
        final key = inner.split(':').first.trim().toLowerCase();
        if (const [
          'title',
          'artist',
          'key',
          'capo',
          'tempo',
          'youtube',
          'local_audio',
          'local-audio',
        ].contains(key)) {
          metaLines.add(t);
        }
      }
    }
    return metaLines.join('\n');
  }

  String _stripMetadata(String content) {
    final out = <String>[];
    for (final line in content.split('\n')) {
      final t = line.trim();
      if (t.startsWith('{') && t.endsWith('}')) {
        final inner = t.substring(1, t.length - 1).trim();
        final key = inner.split(':').first.trim().toLowerCase();
        if (const [
          'title',
          'artist',
          'key',
          'capo',
          'tempo',
          'youtube',
          'local_audio',
          'local-audio',
        ].contains(key)) {
          continue;
        }
      }
      out.add(line);
    }
    return out.join('\n').trim();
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
    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      final current = _scrollController.offset;
      if (current >= max) {
        _autoScrollTimer?.cancel();
        if (mounted) setState(() => _autoScrollEnabled = false);
        return;
      }
      _scrollController
          .jumpTo((current + _autoScrollSpeed * 0.6).clamp(0.0, max));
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
      if (mounted && _autoScrollEnabled) _startAutoScrollTimer();
    });
  }

  void _onPlaybackPosition(Duration position) {
    final newSecond = position.inSeconds;
    final changed = newSecond != _currentPlaybackSeconds;

    if (changed) _currentPlaybackSeconds = newSecond;

    if (_parsed.mode == ParseMode.timeline) {
      int? activeIndex;
      for (var i = 0; i < _parsed.timelineChords.length; i++) {
        final chordSec =
            timestampToSeconds(_parsed.timelineChords[i].timestamp);
        if (newSecond >= chordSec) {
          activeIndex = i;
        } else {
          break;
        }
      }
      if (activeIndex != _activeTimelineIndex) {
        setState(() => _activeTimelineIndex = activeIndex);
        if (activeIndex != null) _scrollToActiveChord(activeIndex);
      }
    } else {
      if (changed && _recorderMode) setState(() {});
    }
  }

  void _scrollToActiveChord(int index) {
    final ctx = _chordKeys[index]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.4,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    );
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
          _youtubeId = extractYoutubeVideoId(_song.youtube);
          _localAudioPath =
              _song.localAudio.isNotEmpty ? _song.localAudio : null;
        } else {
          Navigator.of(context).popUntil((route) => route.isFirst);
          return;
        }
        _autoScrollEnabled =
            wasEnabled && _transpose == 0 ? wasEnabled : false;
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
            icon: Icon(_recorderMode
                ? Icons.fiber_manual_record
                : Icons.radio_button_unchecked),
            color: _recorderMode ? Colors.red : null,
            tooltip:
                _recorderMode ? 'Stop recording' : 'Record chords live',
            onPressed: _toggleRecorderMode,
          ),
          IconButton(
            icon: _fetchingLyrics
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            tooltip: 'Auto-Fetch Lyrics & Chords',
            onPressed: _fetchingLyrics ? null : _autoFetchLyrics,
          ),
          IconButton(
            icon: const Icon(Icons.smart_display),
            tooltip: 'Link YouTube URL/ID',
            onPressed: _linkYoutubeFromViewer,
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: _editSong,
            tooltip: 'Edit',
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Column(
              children: [
                if (_youtubeId != null && _showYoutube)
                  YoutubePlayerBar(
                    videoId: _youtubeId!,
                    onPosition: _onPlaybackPosition,
                    onClose: () => setState(() => _showYoutube = false),
                  ),
                if (_localAudioPath != null && _showAudio)
                  AudioPlayerBar(
                    filePath: _localAudioPath!,
                    onPosition: _onPlaybackPosition,
                    onClose: () => setState(() => _showAudio = false),
                  ),
                _toolbar(settings, theme),
                if (_autoScrollEnabled) _speedSlider(theme),
                if (_scraperRunning && !_hasAnyChords(song))
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Loading chords...',
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: !_dbLoaded
                      ? const Center(child: CircularProgressIndicator())
                      : _isBodyEmpty(song)
                          ? _emptyBodyWidget(theme)
                          : NotificationListener<ScrollNotification>(
                              onNotification: (notification) {
                                if (notification is ScrollStartNotification &&
                                    notification.dragDetails != null) {
                                  _pauseForTouch();
                                } else if (notification
                                    is ScrollEndNotification) {
                                  _scheduleResume();
                                }
                                return false;
                              },
                              child: SingleChildScrollView(
                                controller: _scrollController,
                                padding:
                                    const EdgeInsets.fromLTRB(16, 8, 16, 96),
                                child: song.mode == ParseMode.timeline
                                    ? _timelineView(song, settings, theme)
                                    : _lyricView(song, settings, theme),
                              ),
                            ),
                ),
                if (_recorderMode)
                  ChordRecorderPanel(
                    currentSeconds: _currentPlaybackSeconds,
                    recordedChords: _recordedChords,
                    onRecord: _recordChord,
                    onClear: () => setState(() => _recordedChords.clear()),
                    onSave: _saveRecording,
                    onClose: _closeRecorder,
                  ),
              ],
            ),
          ),
          if (_scraperAttached && _scraperController != null)
            Positioned(
              left: -2000,
              top: -2000,
              child: SizedBox(
                width: 2,
                height: 2,
                child: WebViewWidget(controller: _scraperController!),
              ),
            ),
        ],
      ),
    );
  }

  Widget _emptyBodyWidget(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_outlined,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              'This song has no lyrics or chords yet',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Auto-fetch from the internet, or paste from your clipboard.',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _fetchingLyrics ? null : _autoFetchLyrics,
              icon: _fetchingLyrics
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome),
              label: const Text('Auto-Fetch Lyrics & Chords'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _pasteLyricsFromClipboard,
              icon: const Icon(Icons.content_paste),
              label: const Text('Paste Lyrics / Chords'),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleRecorderMode() {
    if (_recorderMode) {
      _closeRecorder();
    } else {
      setState(() => _recorderMode = true);
    }
  }

  Future<void> _closeRecorder() async {
    if (_recordedChords.isNotEmpty) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard recording?'),
          content: Text(
            'You have ${_recordedChords.length} recorded chords. Discard them?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }
    setState(() {
      _recorderMode = false;
      _recordedChords.clear();
    });
  }

  void _recordChord(String chord) {
    setState(() {
      _recordedChords.add(RecordedChord(_currentPlaybackSeconds, chord));
    });
  }

  Future<void> _saveRecording() async {
    if (_recordedChords.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No chords recorded')),
      );
      return;
    }

    final sorted = List<RecordedChord>.from(_recordedChords)
      ..sort((a, b) => a.seconds.compareTo(b.seconds));

    final buffer = StringBuffer();
    final now = DateTime.now();
    final newTitle = _song.title.isEmpty
        ? 'Live Recording ${now.hour}:${now.minute.toString().padLeft(2, '0')}'
        : '${_song.title} (Live)';
    buffer.writeln('{title: $newTitle}');
    if (_song.artist.isNotEmpty) buffer.writeln('{artist: ${_song.artist}}');
    buffer.writeln('{key: ${_parsed.key}}');
    if (_song.youtube.isNotEmpty) buffer.writeln('{youtube: ${_song.youtube}}');
    if (_song.localAudio.isNotEmpty) {
      buffer.writeln('{local_audio: ${_song.localAudio}}');
    }
    buffer.writeln();
    buffer.writeln('{comment: Live Chords}');
    for (final rc in sorted) {
      buffer.writeln('[${formatSeconds(rc.seconds)}]${rc.chord}');
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final newSong = Song(
      id: nowMs.toString(),
      title: newTitle,
      artist: _song.artist,
      key: _parsed.key,
      youtube: _song.youtube,
      localAudio: _song.localAudio,
      content: buffer.toString(),
      createdAt: nowMs,
      updatedAt: nowMs,
    );

    await widget.repository.save(newSong);

    if (mounted) {
      setState(() {
        _recordedChords.clear();
        _recorderMode = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved: $newTitle')),
      );
    }
  }

  Future<void> _linkYoutubeFromViewer() async {
    final controller = TextEditingController(text: _song.youtube);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Link YouTube URL/ID'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'https://youtube.com/watch?v=... or video ID',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              final id = extractYoutubeVideoId(controller.text);
              Navigator.of(ctx).pop(id ?? '');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null && result.isNotEmpty) {
      final updated = _song.copyWith(
        youtube: result,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      await widget.repository.save(updated);
      if (mounted) {
        setState(() {
          _song = updated;
          _youtubeId = result;
          _showYoutube = true;
        });
      }
    }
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
            onPressed: () => settings.setFontSize(settings.fontSize - 1),
            tooltip: 'Smaller text',
            visualDensity: VisualDensity.compact,
          ),
          Text(
            '${settings.fontSize.toStringAsFixed(0)}pt',
            style: const TextStyle(fontSize: 12),
          ),
          IconButton(
            icon: const Icon(Icons.text_increase),
            onPressed: () => settings.setFontSize(settings.fontSize + 1),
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
            tooltip: _autoScrollEnabled
                ? 'Pause auto-scroll'
                : 'Start auto-scroll',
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
          segments.add(
              _Segment(chord: null, text: line.text.substring(pos, cPos)));
          pos = cPos;
        }
        final nextPos = i < sorted.length - 1
            ? sorted[i + 1].position.clamp(pos, line.text.length)
            : line.text.length;
        segments.add(_Segment(
            chord: chord.name, text: line.text.substring(pos, nextPos)));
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
                onTap: seg.chord == null ? null : () => _onChordTap(seg.chord!),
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
              Text(seg.text.isEmpty ? ' ' : seg.text,
                  style: TextStyle(fontSize: fontSize)),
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
      children: song.timelineChords.asMap().entries.map((entry) {
        final index = entry.key;
        final chord = entry.value;
        final isActive = index == _activeTimelineIndex;

        _chordKeys.putIfAbsent(index, () => GlobalKey());

        return Padding(
          key: _chordKeys[index],
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Text(
                  chord.timestamp,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: isActive
                        ? settings.chordColor
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight:
                        isActive ? FontWeight.bold : FontWeight.normal,
                    fontSize: fontSize * 0.85,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              GestureDetector(
                onTap: () => _onChordTap(chord.name),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: isActive
                        ? settings.chordColor.withOpacity(0.22)
                        : theme.colorScheme.surfaceVariant,
                    borderRadius: BorderRadius.circular(12),
                    border: isActive
                        ? Border.all(color: settings.chordColor, width: 2)
                        : null,
                    boxShadow: isActive
                        ? [
                            BoxShadow(
                              color: settings.chordColor.withOpacity(0.35),
                              blurRadius: 8,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    chord.name,
                    style: TextStyle(
                      fontSize: fontSize * (isActive ? 1.45 : 1.3),
                      fontWeight: FontWeight.bold,
                      color: isActive
                          ? settings.chordColor
                          : settings.chordColor.withOpacity(0.85),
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
