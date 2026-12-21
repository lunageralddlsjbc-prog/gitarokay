import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/chordpro_parser.dart';
import '../services/song_repository.dart';

const _blankTemplate = '''{title: New Song}
{artist: Unknown}
{key: C}
{capo: 0}
{tempo: 120}

{comment: Verse}
[C]Write your [G]lyrics here with [Am]inline chords [F]

{comment: Chorus}
[F]Chorus [C]line [G]here [Am]
''';

const _timelineTemplate = '''{title: New Song (Timeline)}
{artist: Unknown}
{key: C}
{capo: 0}

{comment: Intro}
[00:00]C  [00:05]Am
{comment: Verse}
[00:10]F  [00:15]G  [00:20]C
''';

class EditorScreen extends StatefulWidget {
  final SongRepository repository;
  final Song? existing;

  const EditorScreen({
    super.key,
    required this.repository,
    this.existing,
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  late final TextEditingController _contentController;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleController = TextEditingController(text: e?.title ?? '');
    _artistController = TextEditingController(text: e?.artist ?? '');
    _contentController = TextEditingController(text: e?.content ?? '');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final content = _contentController.text.trim();
    if (content.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter some ChordPro content')),
      );
      return;
    }

    final parsed = ChordProParser.parse(content);
    final now = DateTime.now().millisecondsSinceEpoch;
    final title = _titleController.text.trim().isNotEmpty
        ? _titleController.text.trim()
        : (parsed.title.isNotEmpty ? parsed.title : 'Untitled');
    final artist = _artistController.text.trim().isNotEmpty
        ? _artistController.text.trim()
        : parsed.artist;

    final song = Song(
      id: widget.existing?.id ?? now.toString(),
      title: title,
      artist: artist,
      key: parsed.key,
      capo: parsed.capo,
      tempo: parsed.tempo,
      youtube: parsed.youtube,
      localAudio: parsed.localAudio,
      content: content,
      createdAt: widget.existing?.createdAt ?? now,
      updatedAt: now,
    );

    await widget.repository.save(song);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'New Song' : 'Edit Song'),
        actions: [
          IconButton(
            onPressed: _save,
            icon: const Icon(Icons.save),
            tooltip: 'Save',
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Title (optional)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _artistController,
              decoration: const InputDecoration(
                labelText: 'Artist (optional)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      _contentController.text = _blankTemplate;
                    },
                    child: const Text('Insert Lyric+Chord Template'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      _contentController.text = _timelineTemplate;
                    },
                    child: const Text('Insert Timeline Template'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: TextField(
                controller: _contentController,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                decoration: const InputDecoration(
                  labelText: 'ChordPro content',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
