import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../theme/app_theme.dart';

class FullScreenImageScreen extends StatelessWidget {
  final String url;
  final String title;

  const FullScreenImageScreen({super.key, required this.url, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15)),
        actions: [
          IconButton(
            tooltip: 'فتح / تحميل',
            icon: const Icon(Icons.download_rounded, color: Colors.white),
            onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          ),
        ],
      ),
      body: InteractiveViewer(
        minScale: 0.8,
        maxScale: 4.0,
        child: Center(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            loadingBuilder: (ctx, child, progress) {
              if (progress == null) return child;
              return const Center(child: CircularProgressIndicator(color: AppColors.emerald));
            },
            errorBuilder: (_, _, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 54),
                const SizedBox(height: 10),
                const Text('تعذر عرض الصورة هنا', style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new, color: Colors.white),
                  label: const Text('فتح في المتصفح', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class InAppVideoPlayerScreen extends StatefulWidget {
  final String url;
  final String title;

  const InAppVideoPlayerScreen({super.key, required this.url, required this.title});

  @override
  State<InAppVideoPlayerScreen> createState() => _InAppVideoPlayerScreenState();
}

class _InAppVideoPlayerScreenState extends State<InAppVideoPlayerScreen> {
  late VideoPlayerController _controller;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url))
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() => _ready = true);
        _controller.play();
      }).catchError((e) {
        if (!mounted) return;
        setState(() => _error = e.toString());
      });
    _controller.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15)),
        actions: [
          IconButton(
            tooltip: 'فتح خارجي / تحميل',
            icon: const Icon(Icons.open_in_new_rounded, color: Colors.white),
            onPressed: () => launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication),
          ),
        ],
      ),
      body: Center(
        child: _error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.videocam_off_outlined, color: Colors.white54, size: 54),
                    const SizedBox(height: 10),
                    const Text('تعذر تشغيل الفيديو داخل التطبيق', style: TextStyle(color: Colors.white)),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('تشغيل في مشغل الهاتف'),
                    ),
                  ],
                ),
              )
            : !_ready
                ? const CircularProgressIndicator(color: AppColors.emerald)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: _controller.value.aspectRatio > 0 ? _controller.value.aspectRatio : 16 / 9,
                            child: GestureDetector(
                              onTap: () => _controller.value.isPlaying ? _controller.pause() : _controller.play(),
                              child: VideoPlayer(_controller),
                            ),
                          ),
                        ),
                      ),
                      Container(
                        color: Colors.black87,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: SafeArea(
                          top: false,
                          child: Row(
                            children: [
                              IconButton(
                                icon: Icon(
                                  _controller.value.isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
                                  color: AppColors.emerald,
                                  size: 36,
                                ),
                                onPressed: () => _controller.value.isPlaying ? _controller.pause() : _controller.play(),
                              ),
                              Text(_fmt(_controller.value.position), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                              Expanded(
                                child: VideoProgressIndicator(
                                  _controller,
                                  allowScrubbing: true,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  colors: const VideoProgressColors(
                                    playedColor: AppColors.emerald,
                                    bufferedColor: Colors.white30,
                                    backgroundColor: Colors.white12,
                                  ),
                                ),
                              ),
                              Text(_fmt(_controller.value.duration), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
