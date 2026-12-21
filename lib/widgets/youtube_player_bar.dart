import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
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
        enableCaption: false,
        origin: 'https://www.youtube-nocookie.com',
      ),
    );
    _controller.videoStateStream.listen((state) {
      widget.onPosition?.call(state.position);
    });
  }

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }

  Future<void> _openInYouTube() async {
    final url = Uri.parse('https://www.youtube.com/watch?v=${widget.videoId}');
    try {
      final launched =
          await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open YouTube app')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open YouTube app')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      color: theme.colorScheme.surfaceContainerHighest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                icon: const Icon(Icons.open_in_new, size: 18),
                onPressed: _openInYouTube,
                tooltip: 'Open in YouTube app',
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: Icon(
                    _collapsed ? Icons.expand_more : Icons.expand_less),
                onPressed: () => setState(() => _collapsed = !_collapsed),
                tooltip: _collapsed ? 'Expand' : 'Collapse',
                visualDensity: VisualDensity.compact,
              ),
              if (widget.onClose != null)
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: widget.onClose,
                  tooltip: 'Close player',
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          if (!_collapsed)
            SizedBox(
              width: double.infinity,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: YoutubePlayer(
                  controller: _controller,
                  aspectRatio: 16 / 9,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
