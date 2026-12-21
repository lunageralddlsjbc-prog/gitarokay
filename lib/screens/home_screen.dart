import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/chordpro_parser.dart';
import '../services/song_repository.dart';
import 'editor_screen.dart';
import 'song_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  final SongRepository repository;

  const HomeScreen({super.key, required this.repository});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _query = '';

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('GitaraOkay'),
        centerTitle: false,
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
          Expanded(
            child: StreamBuilder<List<Song>>(
              stream: widget.repository.watchAll(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final allSongs = snapshot.data!;
                final songs = _query.isEmpty
                    ? allSongs
                    : allSongs
                        .where((s) =>
                            s.title
                                .toLowerCase()
                                .contains(_query.toLowerCase()) ||
                            s.artist
                                .toLowerCase()
                                .contains(_query.toLowerCase()))
                        .toList();

                if (songs.isEmpty) {
                  return Center(
                    child: Text(
                      allSongs.isEmpty
                          ? 'No songs yet\nTap + to create or the file icon to import.'
                          : 'No matches',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: songs.length,
                  itemBuilder: (context, i) {
                    final song = songs[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(song.title.isEmpty
                            ? 'Untitled'
                            : song.title),
                        subtitle: Text(
                          '${song.artist.isEmpty ? 'Unknown artist' : song.artist}  ·  Key: ${song.key}  ·  Capo: ${song.capo}',
                        ),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => SongDetailScreen(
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
