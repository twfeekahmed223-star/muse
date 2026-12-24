import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

const kReactionEmojis = ['❤️', '👍', '👎', '😂', '🔥', '👀', '✅'];

class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isMe;
  final String? ownerId;
  final void Function(String emoji) onReact;
  final VoidCallback onReply;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isMe,
    this.ownerId,
    required this.onReact,
    required this.onReply,
  });

  @override
  Widget build(BuildContext context) {
    if (message.senderType == 'system') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 20),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF182229),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              message.content,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
            ),
          ),
        ),
      );
    }

    final isMuse = message.senderType == 'muse';
    final isOwnerSender = ownerId != null && message.senderType == 'user' && message.senderId == ownerId;

    final bubbleColor = isMe
        ? AppColors.emeraldDark
        : isMuse
            ? AppColors.museBubble
            : AppColors.otherBubble;

    // Group reactions by emoji
    final Map<String, List<MessageReaction>> grouped = {};
    for (final r in message.reactions) {
      grouped.putIfAbsent(r.emoji, () => []).add(r);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Column(
        crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onLongPress: () => _showReactionSheet(context),
            onDoubleTap: () => onReact('❤️'),
            child: Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(14),
                  topRight: const Radius.circular(14),
                  bottomLeft: Radius.circular(isMe ? 14 : 4),
                  bottomRight: Radius.circular(isMe ? 4 : 14),
                ),
                border: isMuse
                    ? Border.all(color: AppColors.museViolet.withValues(alpha: 0.45), width: 1)
                    : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isMe)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            message.senderName,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12.5,
                              color: isMuse ? const Color(0xFFA78BFA) : AppColors.usBlue,
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (isMuse)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: AppColors.museViolet.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                '✨ ميوز AI',
                                style: TextStyle(fontSize: 10, color: Color(0xFFC4B5FD)),
                              ),
                            )
                          else if (isOwnerSender)
                            const Text('👑 المالك', style: TextStyle(fontSize: 10, color: AppColors.warning)),
                        ],
                      ),
                    ),
                  if (message.media != null) _buildMediaPreview(context, message.media!),
                  _buildHighlightedText(message.content),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        _formatTime(message.createdAt),
                        style: const TextStyle(fontSize: 10.5, color: Color(0xFFB0BEC5)),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () => _showReactionSheet(context),
                        child: const Icon(Icons.add_reaction_outlined, size: 15, color: Color(0xFF94A3B8)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (grouped.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: grouped.entries.map((entry) {
                  final emoji = entry.key;
                  final list = entry.value;
                  return InkWell(
                    onTap: () => onReact(emoji),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.appBar,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        '$emoji ${list.length}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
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
          style: const TextStyle(color: Color(0xFF53BDEB), fontWeight: FontWeight.bold),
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
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.network(
            fullUrl,
            height: 180,
            width: 240,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              padding: const EdgeInsets.all(12),
              color: Colors.black26,
              child: Text('🖼️ ${media.originalName}'),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        onTap: () => launchUrl(Uri.parse(fullUrl), mode: LaunchMode.externalApplication),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.black26,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.insert_drive_file_rounded, color: AppColors.emerald),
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
      backgroundColor: AppColors.appBar,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('تفاعل مع الرسالة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 14),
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
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Text(e, style: const TextStyle(fontSize: 24)),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.reply_rounded, color: AppColors.emerald),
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
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}
