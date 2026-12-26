import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import 'media_viewer_screen.dart';
import 'muse_avatar.dart';

const kReactionEmojis = ['❤️', '👍', '👎', '😂', '🔥', '👀', '✅'];

class WhatsAppCheckmarks extends StatelessWidget {
  final String status; // sent (✓ offline) | delivered (✓✓ gray online) | read (✓✓ GREEN responding)
  final double size;

  const WhatsAppCheckmarks({super.key, required this.status, this.size = 15});

  @override
  Widget build(BuildContext context) {
    if (status == 'read') {
      return Icon(Icons.done_all_rounded, size: size, color: AppColors.emerald);
    }
    if (status == 'delivered') {
      return Icon(Icons.done_all_rounded, size: size, color: AppColors.checkGray);
    }
    return Icon(Icons.done_rounded, size: size, color: AppColors.checkGray);
  }
}

class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isMe;
  final bool isGroup;
  final String? senderAvatarKey;
  final String? senderAvatarUrl;
  final void Function(String emoji) onReact;
  final VoidCallback onReply;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isMe,
    this.isGroup = false,
    this.senderAvatarKey,
    this.senderAvatarUrl,
    required this.onReact,
    required this.onReply,
  });

  @override
  Widget build(BuildContext context) {
    if (message.senderType == 'system') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 3, offset: const Offset(0, 1)),
              ],
            ),
            child: Text(
              message.content,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ),
        ),
      );
    }

    final isMuse = message.senderType == 'muse';
    final bubbleColor = isMe ? AppColors.outgoingBubble : AppColors.incomingBubble;

    final Map<String, List<MessageReaction>> grouped = {};
    for (final r in message.reactions) {
      grouped.putIfAbsent(r.emoji, () => []).add(r);
    }

    final bubbleColumn = Column(
      crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onLongPress: () => _showReactionSheet(context),
          onDoubleTap: () => onReact('❤️'),
          child: Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.74),
            padding: const EdgeInsets.fromLTRB(11, 7, 11, 6),
            decoration: BoxDecoration(
              color: bubbleColor,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(14),
                topRight: const Radius.circular(14),
                bottomLeft: Radius.circular(isMe ? 14 : 3),
                bottomRight: Radius.circular(isMe ? 3 : 14),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isMe && isGroup)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          message.senderName,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                            color: isMuse ? AppColors.emeraldDark : AppColors.badgeBlue,
                          ),
                        ),
                        if (isMuse) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.emerald.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'AI',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: AppColors.emeraldDark),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (message.media != null) _buildMediaPreview(context, message.media!),
                if (message.media == null || !message.media!.isAudio || (message.content != message.media!.originalName && message.content != 'رسالة صوتية'))
                  _buildHighlightedText(message.content),
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      _formatTime(message.createdAt),
                      style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: 4),
                      WhatsAppCheckmarks(status: message.status, size: 15),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        if (grouped.isNotEmpty)
          Transform.translate(
            offset: const Offset(0, -4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Wrap(
                spacing: 4,
                children: grouped.entries.map((entry) {
                  return InkWell(
                    onTap: () => onReact(entry.key),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 2)],
                      ),
                      child: Text(
                        entry.value.length > 1 ? '${entry.key} ${entry.value.length}' : entry.key,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
      ],
    );

    if (!isMe && isGroup) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            MuseAvatar(
              avatarKey: isMuse ? (senderAvatarKey ?? 'muse_01') : null,
              networkUrl: senderAvatarUrl,
              fallbackLetter: message.senderName,
              radius: 16,
            ),
            const SizedBox(width: 6),
            Flexible(child: bubbleColumn),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Align(
        alignment: isMe ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: bubbleColumn,
      ),
    );
  }

  Widget _buildHighlightedText(String text) {
    final spans = <TextSpan>[];
    final words = text.split(' ');
    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      final suffix = i < words.length - 1 ? ' ' : '';
      if (w.startsWith('@') && w.length > 1) {
        spans.add(TextSpan(
          text: '$w$suffix',
          style: const TextStyle(color: AppColors.badgeBlue, fontWeight: FontWeight.w700),
        ));
      } else {
        spans.add(TextSpan(text: '$w$suffix'));
      }
    }
    return SelectableText.rich(
      TextSpan(
        style: const TextStyle(color: AppColors.textPrimary, fontSize: 14.5, height: 1.38),
        children: spans,
      ),
    );
  }

  Widget _buildMediaPreview(BuildContext context, MediaAttachment media) {
    final fullUrl = ApiService.instance.resolveMediaUrl(media.url);
    if (media.isImage) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: GestureDetector(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => FullScreenImageScreen(url: fullUrl, title: media.originalName)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              fullUrl,
              height: 190,
              width: 240,
              fit: BoxFit.cover,
              loadingBuilder: (_, child, progress) {
                if (progress == null) return child;
                return Container(
                  height: 150,
                  width: 240,
                  color: AppColors.surfaceGray,
                  child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                );
              },
              errorBuilder: (_, _, _) => Container(
                padding: const EdgeInsets.all(14),
                color: AppColors.surfaceGray,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.image_outlined, color: AppColors.emeraldDark),
                    const SizedBox(width: 8),
                    Flexible(child: Text(media.originalName, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (media.isVideo) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: GestureDetector(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => InAppVideoPlayerScreen(url: fullUrl, title: media.originalName)),
          ),
          child: Container(
            width: 240,
            height: 145,
            decoration: BoxDecoration(
              color: const Color(0xFF111B21),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                const CircleAvatar(
                  radius: 26,
                  backgroundColor: Color(0xCC00A884),
                  child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
                ),
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 8,
                  child: Row(
                    children: [
                      const Icon(Icons.videocam_rounded, color: Colors.white70, size: 16),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          media.originalName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        '${(media.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                        style: const TextStyle(color: Colors.white70, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (media.isAudio) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: _AudioMessagePlayer(url: fullUrl),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        onTap: () => launchUrl(Uri.parse(fullUrl), mode: LaunchMode.externalApplication),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.surfaceGray,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.insert_drive_file_rounded, color: AppColors.emeraldDark),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media.originalName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    Text(
                      '${(media.sizeBytes / 1024).toStringAsFixed(1)} KB',
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showReactionSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: kReactionEmojis.map((e) {
                return InkWell(
                  onTap: () {
                    Navigator.pop(context);
                    onReact(e);
                  },
                  borderRadius: BorderRadius.circular(24),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceGray,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Text(e, style: const TextStyle(fontSize: 24)),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.reply_rounded, color: AppColors.emeraldDark),
              title: const Text('رد على الرسالة'),
              onTap: () {
                Navigator.pop(context);
                onReply();
              },
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(String iso) {
    final dt = DateTime.tryParse(iso.replaceFirst(' ', 'T'));
    if (dt == null) return '';
    final local = dt.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}

class _AudioMessagePlayer extends StatefulWidget {
  final String url;

  const _AudioMessagePlayer({required this.url});

  @override
  State<_AudioMessagePlayer> createState() => _AudioMessagePlayerState();
}

class _AudioMessagePlayerState extends State<_AudioMessagePlayer> {
  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;

  @override
  void initState() {
    super.initState();
    _player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _playing = s == PlayerState.playing);
    });
    _player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _dur = d);
    });
    _player.onPositionChanged.listen((p) {
      if (mounted) setState(() => _pos = p);
    });
    _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _playing = false;
          _pos = Duration.zero;
        });
      }
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
    } else {
      await _player.play(UrlSource(widget.url));
    }
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = _dur.inMilliseconds > 0 ? _dur.inMilliseconds.toDouble() : 1.0;
    final valMs = _pos.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();

    return SizedBox(
      width: 220,
      child: Row(
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: AppColors.emerald,
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 22),
              onPressed: _toggle,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    overlayShape: SliderComponentShape.noOverlay,
                  ),
                  child: Slider(
                    value: valMs,
                    min: 0,
                    max: maxMs,
                    activeColor: AppColors.emeraldDark,
                    inactiveColor: AppColors.border,
                    onChanged: (v) => _player.seek(Duration(milliseconds: v.toInt())),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    _dur.inSeconds > 0 ? '${_fmt(_pos)} / ${_fmt(_dur)}' : 'رسالة صوتية 🎙️',
                    style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
