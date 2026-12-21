import 'dart:io';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import '../services/youtube_utils.dart';

class AudioPlayerBar extends StatefulWidget {
  final String filePath;
  final void Function(Duration position)? onPosition;
  final VoidCallback? onClose;

  const AudioPlayerBar({
    super.key,
    required this.filePath,
    this.onPosition,
    this.onClose,
  });

  @override
  State<AudioPlayerBar> createState() => _AudioPlayerBarState();
}

class _AudioPlayerBarState extends State<AudioPlayerBar> {
  final AudioPlayer _player = AudioPlayer();
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _playing = false;
  double _speed = 1.0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final file = File(widget.filePath);
      if (!await file.exists()) return;
      final dur = await _player.setFilePath(widget.filePath);
      if (!mounted) return;
      setState(() => _duration = dur ?? Duration.zero);

      _player.positionStream.listen((p) {
        if (!mounted) return;
        setState(() => _position = p);
        widget.onPosition?.call(p);
      });
      _player.playerStateStream.listen((s) {
        if (!mounted) return;
        setState(() => _playing = s.playing);
      });
    } catch (_) {
      // Ignore load failures; bar still renders.
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    if (_playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> _cycleSpeed() async {
    final next = _speed == 1.0 ? 0.75 : 1.0;
    await _player.setSpeed(next);
    if (mounted) setState(() => _speed = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxMs = _duration.inMilliseconds == 0
        ? 1.0
        : _duration.inMilliseconds.toDouble();
    final posMs = _position.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();

    return Container(
      color: theme.colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                onPressed: _togglePlay,
                tooltip: _playing ? 'Pause' : 'Play',
              ),
              Text(formatSeconds(_position.inSeconds),
                  style: const TextStyle(fontSize: 12)),
              Expanded(
                child: Slider(
                  value: posMs,
                  min: 0,
                  max: maxMs,
                  onChanged: (v) =>
                      _player.seek(Duration(milliseconds: v.toInt())),
                ),
              ),
              Text(formatSeconds(_duration.inSeconds),
                  style: const TextStyle(fontSize: 12)),
              TextButton(
                onPressed: _cycleSpeed,
                child: Text('${_speed.toStringAsFixed(2)}x'),
              ),
              if (widget.onClose != null)
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: widget.onClose,
                  tooltip: 'Close audio',
                ),
            ],
          ),
        ],
      ),
    );
  }
}
