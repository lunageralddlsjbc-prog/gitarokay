import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/song.dart';
import '../providers/settings_provider.dart';
import '../services/chordpro_parser.dart';
import '../services/lyrics_chord_fetcher.dart';
import '../services/smart_paste_converter.dart';
import '../services/song_repository.dart';
import '../services/youtube_search_service.dart';
import 'editor_screen.dart';
import 'song_viewer_screen.dart';

enum SortBy { recent, titleAZ, artistAZ }

class HomeScreen extends StatefulWidget {
  final SongRepository repository;
  const HomeScreen({super.key, required this.repository});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _query = '';
  String _selectedKey = 'All';
  ParseMode? _selectedFormat;
  SortBy _sortBy = SortBy.recent;
  bool _youtubeSearchLoading = false;

  static const _keyFilters = ['All', 'C', 'G', 'D', 'Am', 'Em'];

  Future<bool> _confirmDeleteDialog(Song song) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this song?'),
        content: Text(
          '"${song.title.isEmpty ? 'Untitled' : song.title}" will be permanently removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _importFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['cho', 'txt'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) return;

    final content = String.fromCharCodes(bytes);
    final parsed = ChordProParser.parse(content);
    final now = DateTime.now().millisecondsSinceEpoch;

    final song = Song(
      id: now.toString(),
      title: parsed.title.isNotEmpty ? parsed.title : file.name,
      artist: parsed.artist,
      key: parsed.key,
      capo: parsed.capo,
      tempo: parsed.tempo,
      youtube: parsed.youtube,
      localAudio: parsed.localAudio,
      content: content,
      createdAt: now,
      updatedAt: now,
    );

    await widget.repository.save(song);
    if (mounted) setState(() {});
  }

  Future<void> _smartPaste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data == null || data.text == null || data.text!.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clipboard is empty')),
        );
      }
      return;
    }

    final input = data.text!;
    final converted = SmartPasteConverter.convert(input);
    final content = converted ?? input;

    final parsed = ChordProParser.parse(content);
    final now = DateTime.now().millisecondsSinceEpoch;

    final song = Song(
      id: now.toString(),
      title: parsed.title.isNotEmpty
          ? parsed.title
          : 'Smart Paste ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}',
      artist: parsed.artist,
      key: parsed.key,
      capo: parsed.capo,
      tempo: parsed.tempo,
      youtube: parsed.youtube,
      localAudio: parsed.localAudio,
      content: content,
      createdAt: now,
      updatedAt: now,
    );

    await widget.repository.save(song);
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(converted != null
              ? 'Saved: ${song.title}'
              : 'Saved (already ChordPro): ${song.title}'),
        ),
      );
    }
  }

  Future<void> _searchYoutubeForQuery() async {
    setState(() => _youtubeSearchLoading = true);

    final results = await YoutubeSearchService.search(_query);

    if (!mounted) return;
    setState(() => _youtubeSearchLoading = false);

    if (results.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No YouTube results. Check your connection.'),
        ),
      );
      return;
    }

    final selected = await showDialog<YoutubeSearchResult>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('YouTube: "$_query"'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: results.length,
            itemBuilder: (context, i) {
              final r = results[i];
              return ListTile(
                leading: SizedBox(
                  width: 60,
                  height: 45,
                  child: Image.network(
                    r.thumbnailUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.music_note),
                  ),
                ),
                title: Text(r.title,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(r.author),
                onTap: () => Navigator.of(ctx).pop(r),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (selected == null) return;

    // Fetch real chord sheet in background
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 10),
          content: Text('Searching for real chord sheet online...'),
        ),
      );
    }

    final fetch = await LyricsChordFetcher.fetchChordSheetWithFallback(
      rawTitle: selected.title,
      author: selected.author,
      videoId: selected.videoId,
      captionsFetcher: YoutubeSearchService.fetchCaptions,
    );

    if (!mounted) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final (cleanArtist, cleanTrack) =
        LyricsChordFetcher.cleanTitle(selected.title, author: selected.author);

    String content;
    String songKey;
    bool autoStartRecorder = false;
    String? notice;

    if (fetch != null && fetch.status == ChordFetchStatus.chordSheet) {
      // Real chord sheet found — no fake chords anywhere
      songKey = fetch.key ?? 'C';
      content = '''{title: ${fetch.trackName}}
{artist: ${fetch.artist}}
{youtube: ${selected.videoId}}
{key: $songKey}

${fetch.chordSheetText}
''';
    } else if (fetch != null && fetch.hasContent) {
      // Lyrics-only fallback (LRCLIB or captions) — NO fake chords injected
      songKey = 'C';
      notice = fetch.notice;
      content = '''{title: ${fetch.trackName}}
{artist: ${fetch.artist}}
{youtube: ${selected.videoId}}
{key: $songKey}

${fetch.lyricsOnly}
''';
    } else {
      // Nothing at all — timeline template + auto-open recorder
      songKey = 'C';
      autoStartRecorder = true;
      content = '''{title: $cleanTrack}
{artist: $cleanArtist}
{youtube: ${selected.videoId}}
{key: $songKey}

${LyricsChordFetcher.fallbackTimelineBody(key: songKey)}''';
      notice = 'No lyrics or chord sheet found online yet — record chords live.';
    }

    final song = Song(
      id: now.toString(),
      title: fetch?.trackName ?? cleanTrack,
      artist: fetch?.artist ?? cleanArtist,
      key: songKey,
      youtube: selected.videoId,
      content: content,
      createdAt: now,
      updatedAt: now,
    );

    await widget.repository.save(song);

    if (!mounted) return;
    setState(() => _query = '');

    if (notice != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(notice)),
      );
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SongViewerScreen(
          song: song,
          repository: widget.repository,
          autoStartRecorder: autoStartRecorder,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _cycleTheme() async {
    final settings = context.read<SettingsProvider>();
    final next = switch (settings.themeMode) {
      AppThemeMode.light => AppThemeMode.dark,
      AppThemeMode.dark => AppThemeMode.amoled,
      AppThemeMode.amoled => AppThemeMode.light,
    };
    await settings.setThemeMode(next);
  }

  Future<void> _openSettings() async {
    final settings = context.read<SettingsProvider>();
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Theme', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<AppThemeMode>(
                segments: const [
                  ButtonSegment(
                      value: AppThemeMode.light,
                      label: Text('Light'),
                      icon: Icon(Icons.light_mode)),
                  ButtonSegment(
                      value: AppThemeMode.dark,
                      label: Text('Dark'),
                      icon: Icon(Icons.dark_mode)),
                  ButtonSegment(
                      value: AppThemeMode.amoled,
                      label: Text('AMOLED'),
                      icon: Icon(Icons.contrast)),
                ],
                selected: {settings.themeMode},
                onSelectionChanged: (s) => settings.setThemeMode(s.first),
              ),
              const SizedBox(height: 16),
              Text('Font Size',
                  style: Theme.of(ctx).textTheme.titleMedium),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.text_decrease),
                    onPressed: () =>
                        settings.setFontSize(settings.fontSize - 1),
                  ),
                  Expanded(
                    child: Slider(
                      value: settings.fontSize,
                      min: 12,
                      max: 28,
                      divisions: 16,
                      label: '${settings.fontSize.toStringAsFixed(0)}pt',
                      onChanged: (v) => settings.setFontSize(v),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.text_increase),
                    onPressed: () =>
                        settings.setFontSize(settings.fontSize + 1),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Chord Color',
                  style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (var i = 0;
                      i < SettingsProvider.chordColorPalette.length;
                      i++)
                    GestureDetector(
                      onTap: () => settings.setChordColorIndex(i),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: SettingsProvider.chordColorPalette[i],
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: settings.chordColor ==
                                    SettingsProvider.chordColorPalette[i]
                                ? Theme.of(ctx).colorScheme.onSurface
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  List<Song> _applyFilters(List<Song> allSongs) {
    final filtered = allSongs.where((song) {
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        final parsed = ChordProParser.parse(song.content);
        if (!song.title.toLowerCase().contains(q) &&
            !song.artist.toLowerCase().contains(q) &&
            !parsed.title.toLowerCase().contains(q) &&
            !song.content.toLowerCase().contains(q)) {
          return false;
        }
      }
      if (_selectedKey != 'All') {
        final parsed = ChordProParser.parse(song.content);
        if (parsed.key != _selectedKey) return false;
      }
      if (_selectedFormat != null) {
        final parsed = ChordProParser.parse(song.content);
        if (parsed.mode != _selectedFormat) return false;
      }
      return true;
    }).toList();

    switch (_sortBy) {
      case SortBy.recent:
        filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        break;
      case SortBy.titleAZ:
        filtered.sort((a, b) =>
            a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case SortBy.artistAZ:
        filtered.sort((a, b) =>
            a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
        break;
    }
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('GitaraOkay'),
        centerTitle: false,
        actions: [
          PopupMenuButton<SortBy>(
            icon: const Icon(Icons.sort),
            tooltip: 'Sort',
            onSelected: (v) => setState(() => _sortBy = v),
            itemBuilder: (ctx) => [
              CheckedPopupMenuItem(
                value: SortBy.recent,
                checked: _sortBy == SortBy.recent,
                child: const Text('Recent'),
              ),
              CheckedPopupMenuItem(
                value: SortBy.titleAZ,
                checked: _sortBy == SortBy.titleAZ,
                child: const Text('A-Z'),
              ),
              CheckedPopupMenuItem(
                value: SortBy.artistAZ,
                checked: _sortBy == SortBy.artistAZ,
                child: const Text('Artist'),
              ),
            ],
          ),
          IconButton(
            icon: Icon(switch (settings.themeMode) {
              AppThemeMode.light => Icons.light_mode,
              AppThemeMode.dark => Icons.dark_mode,
              AppThemeMode.amoled => Icons.contrast,
            }),
            onPressed: _cycleTheme,
            tooltip: 'Toggle theme',
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: _openSettings,
            tooltip: 'Settings',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => EditorScreen(repository: widget.repository),
            ),
          );
          if (mounted) setState(() {});
        },
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'Search songs',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: _smartPaste,
                  icon: const Icon(Icons.content_paste),
                  tooltip: 'Smart Paste from Clipboard',
                ),
                IconButton(
                  onPressed: _importFile,
                  icon: const Icon(Icons.file_open),
                  tooltip: 'Import .cho / .txt',
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: const Text('All'),
                    selected:
                        _selectedFormat == null && _selectedKey == 'All',
                    onSelected: (_) => setState(() {
                      _selectedFormat = null;
                      _selectedKey = 'All';
                    }),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: const Text('Lyric+Chord'),
                    selected: _selectedFormat == ParseMode.lyric,
                    onSelected: (_) => setState(() =>
                        _selectedFormat =
                            _selectedFormat == ParseMode.lyric
                                ? null
                                : ParseMode.lyric),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: const Text('Chords-Only'),
                    selected: _selectedFormat == ParseMode.timeline,
                    onSelected: (_) => setState(() =>
                        _selectedFormat =
                            _selectedFormat == ParseMode.timeline
                                ? null
                                : ParseMode.timeline),
                  ),
                ),
                const VerticalDivider(width: 12),
                for (final key in _keyFilters.skip(1))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(key),
                      selected: _selectedKey == key,
                      onSelected: (selected) => setState(
                          () => _selectedKey = selected ? key : 'All'),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Song>>(
              stream: widget.repository.watchAll(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final allSongs = snapshot.data!;
                final songs = _applyFilters(allSongs);

                if (songs.isEmpty) {
                  final hasQuery = _query.isNotEmpty;
                  final emptyLibrary = allSongs.isEmpty;

                  String message;
                  if (hasQuery) {
                    message = 'No local matches for "$_query".';
                  } else if (emptyLibrary) {
                    message =
                        'No songs yet.\nTap + to create, paste to convert, or import .cho / .txt.';
                  } else {
                    message = 'No matches for the current filters.';
                  }

                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            message,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          if (hasQuery) ...[
                            const SizedBox(height: 16),
                            if (_youtubeSearchLoading)
                              const CircularProgressIndicator()
                            else
                              ElevatedButton.icon(
                                icon: const Icon(Icons.smart_display),
                                label: const Text(
                                    'Search YouTube & Create Chord Sheet'),
                                onPressed: _searchYoutubeForQuery,
                              ),
                          ],
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: songs.length,
                  itemBuilder: (context, i) {
                    final song = songs[i];
                    final parsed = ChordProParser.parse(song.content);
                    final modeLabel = parsed.mode == ParseMode.timeline
                        ? 'Chords-Only'
                        : 'Lyric+Chord';
                    return Dismissible(
                      key: ValueKey(song.id),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.delete, color: Colors.white),
                      ),
                      confirmDismiss: (direction) =>
                          _confirmDeleteDialog(song),
                      onDismissed: (direction) {
                        widget.repository.delete(song.id);
                      },
                      child: Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            song.title.isEmpty ? 'Untitled' : song.title,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${song.artist.isEmpty ? 'Unknown artist' : song.artist}  ·  Key: ${song.key}  ·  Capo: ${song.capo}  ·  $modeLabel',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onTap: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => SongViewerScreen(
                                  song: song,
                                  repository: widget.repository,
                                ),
                              ),
                            );
                            if (mounted) setState(() {});
                          },
                          onLongPress: () async {
                            final confirmed = await _confirmDeleteDialog(song);
                            if (confirmed) {
                              await widget.repository.delete(song.id);
                            }
                          },
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
