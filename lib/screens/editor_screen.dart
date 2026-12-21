import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/song.dart';
import '../services/chordpro_parser.dart';
import '../services/lyrics_chord_fetcher.dart';
import '../services/smart_paste_converter.dart';
import '../services/song_repository.dart';
import '../services/youtube_search_service.dart';
import '../services/youtube_utils.dart';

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
  late final TextEditingController _youtubeController;
  late final TextEditingController _audioController;
  bool _fetchingLyrics = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleController = TextEditingController(text: e?.title ?? '');
    _artistController = TextEditingController(text: e?.artist ?? '');
    _contentController = TextEditingController(text: e?.content ?? '');
    _youtubeController = TextEditingController(text: e?.youtube ?? '');
    _audioController = TextEditingController(text: e?.localAudio ?? '');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    _contentController.dispose();
    _youtubeController.dispose();
    _audioController.dispose();
    super.dispose();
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
    _contentController.text = converted ?? input;

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(converted != null
              ? 'Converted to ChordPro format'
              : 'Pasted (already ChordPro)'),
        ),
      );
    }
  }

  Future<void> _autoFetchLyrics() async {
    final rawTitle = _titleController.text.trim();
    final artist = _artistController.text.trim();
    final videoId = extractYoutubeVideoId(_youtubeController.text);

    if (rawTitle.isEmpty && videoId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a title or link YouTube first')),
      );
      return;
    }

    setState(() => _fetchingLyrics = true);

    final fetch = await LyricsChordFetcher.fetchChordSheetWithFallback(
      rawTitle: rawTitle.isEmpty ? 'Unknown Song' : rawTitle,
      author: artist.isEmpty ? null : artist,
      videoId: videoId,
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

    if (_titleController.text.trim().isEmpty) {
      _titleController.text = fetch.trackName;
    }
    if (_artistController.text.trim().isEmpty) {
      _artistController.text = fetch.artist;
    }

    final key = fetch.key ?? 'C';
    final metaBuffer = StringBuffer();
    metaBuffer.writeln('{title: ${fetch.trackName}}');
    metaBuffer.writeln('{artist: ${fetch.artist}}');
    if (videoId != null) metaBuffer.writeln('{youtube: $videoId}');
    metaBuffer.writeln('{key: $key}');
    metaBuffer.writeln();

    if (fetch.status == ChordFetchStatus.chordSheet &&
        fetch.chordSheetText != null) {
      metaBuffer.write(fetch.chordSheetText!);
    } else if (fetch.lyricsOnly != null) {
      metaBuffer.write(fetch.lyricsOnly!);
    }

    _contentController.text = metaBuffer.toString();

    if (mounted) {
      final notice = fetch.notice;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(notice ?? 'Fetched from ${fetch.source}'),
        ),
      );
    }
  }

  Future<void> _linkYoutube() async {
    final controller = TextEditingController(text: _youtubeController.text);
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
    if (result != null) {
      setState(() => _youtubeController.text = result);
    }
  }

  Future<void> _linkLocalAudio() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp3', 'wav', 'm4a', 'aac', 'ogg'],
    );
    if (result != null && result.files.single.path != null) {
      setState(() => _audioController.text = result.files.single.path!);
    }
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existing;
    if (existing == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this song?'),
        content: Text(
          '"${existing.title.isEmpty ? 'Untitled' : existing.title}" will be permanently removed.',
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

    if (confirmed != true) return;

    await widget.repository.delete(existing.id);
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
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
    final youtube = _youtubeController.text.trim().isNotEmpty
        ? _youtubeController.text.trim()
        : parsed.youtube;
    final localAudio = _audioController.text.trim().isNotEmpty
        ? _audioController.text.trim()
        : parsed.localAudio;

    final song = Song(
      id: widget.existing?.id ?? now.toString(),
      title: title,
      artist: artist,
      key: parsed.key,
      capo: parsed.capo,
      tempo: parsed.tempo,
      youtube: youtube,
      localAudio: localAudio,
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
            onPressed: _fetchingLyrics ? null : _autoFetchLyrics,
            icon: _fetchingLyrics
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            tooltip: 'Auto-Fetch Lyrics & Chords',
          ),
          IconButton(
            onPressed: _smartPaste,
            icon: const Icon(Icons.content_paste),
            tooltip: 'Smart Paste from Clipboard',
          ),
          IconButton(
            onPressed: _linkYoutube,
            icon: const Icon(Icons.smart_display),
            tooltip: 'Link YouTube URL/ID',
          ),
          IconButton(
            onPressed: _linkLocalAudio,
            icon: const Icon(Icons.audio_file),
            tooltip: 'Link Local Audio',
          ),
          if (widget.existing != null)
            IconButton(
              onPressed: _confirmDelete,
              icon: const Icon(Icons.delete, color: Colors.red),
              tooltip: 'Delete song',
            ),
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
