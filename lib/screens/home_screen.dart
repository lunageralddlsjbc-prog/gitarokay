import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/song.dart';
import '../providers/settings_provider.dart';
import '../services/chordpro_parser.dart';
import '../services/song_repository.dart';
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

  static const _keyFilters = ['All', 'C', 'G', 'D', 'Am', 'Em'];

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
                const SizedBox(width: 8),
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
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        allSongs.isEmpty
                            ? 'No songs yet.\nTap + to create or the file icon to import .cho / .txt.'
                            : 'No matches for the current filters.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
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
                    return Card(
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
