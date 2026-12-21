import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

class YoutubePlayerBar extends StatefulWidget {
  final String videoId;
  final void Function(Duration position)? onPosition;
  final VoidCallback? onClose;

  const YoutubePlayerBar({
    super.key,
    required this.videoId,
    this.onPosition,
    this.onClose,
  });

  @override
  State<YoutubePlayerBar> createState() => _YoutubePlayerBarState();
}

class _YoutubePlayerBarState extends State<YoutubePlayerBar> {
  late final YoutubePlayerController _controller;
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    _controller = YoutubePlayerController.fromVideoId(
      videoId: widget.videoId,
      autoPlay: false,
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
        mute: false,
        loop: false,
      ),
    );
    _listenPosition();
  }

  void _listenPosition() {
    _controller.videoStateStream.listen((state) {
      if (widget.onPosition != null) {
        widget.onPosition!(state.position);
      }
    });
  }

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Icon(Icons.smart_display,
                    size: 18, color: theme.colorScheme.primary),
              ),
              const Text('YouTube',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const Spacer(),
              IconButton(
                icon: Icon(
                    _collapsed ? Icons.expand_more : Icons.expand_less),
                onPressed: () => setState(() => _collapsed = !_collapsed),
                tooltip: _collapsed ? 'Expand' : 'Collapse',
              ),
              if (widget.onClose != null)
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: widget.onClose,
                  tooltip: 'Close player',
                ),
            ],
          ),
          if (!_collapsed)
            SizedBox(
              height: 200,
              child: YoutubePlayer(controller: _controller),
            ),
        ],
      ),
    );
  }
}
