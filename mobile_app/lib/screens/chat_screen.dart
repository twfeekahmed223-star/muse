import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme.dart';
import '../widgets/message_bubble.dart';
import 'room_info_screen.dart';

class ChatScreen extends StatefulWidget {
  final ChatRoom room;

  const ChatScreen({super.key, required this.room});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _msgCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  List<ChatMessage> _messages = [];
  List<RoomMember> _members = [];
  bool _loading = true;
  bool _sending = false;
  bool _showMentionPicker = false;
  String? _typingLabel;
  ChatMessage? _replyTo;

  StreamSubscription? _msgSub;
  StreamSubscription? _rxSub;
  StreamSubscription? _typingSub;
  StreamSubscription? _memberSub;

  @override
  void initState() {
    super.initState();
    _members = widget.room.members;
    SocketService.instance.joinRoom(widget.room.id);
    _loadMessages();
    _subscribeSockets();

    _msgCtrl.addListener(() {
      final t = _msgCtrl.text;
      final show = t.endsWith('@') || RegExp(r'(?:^|\s)@[^\s]*$').hasMatch(t);
      if (show != _showMentionPicker) {
        setState(() => _showMentionPicker = show);
      }
    });
  }

  void _subscribeSockets() {
    _msgSub = SocketService.instance.onNewMessage.listen((msg) {
      if (msg.roomId != widget.room.id) return;
      if (!mounted) return;
      setState(() {
        if (!_messages.any((m) => m.id == msg.id)) {
          _messages.add(msg);
        }
        _typingLabel = null;
      });
      _scrollToBottom();
    });

    _rxSub = SocketService.instance.onReactionUpdated.listen((ev) {
      if (ev['room_id'] != widget.room.id) return;
      final msgId = ev['message_id'];
      final newRx = (ev['reactions'] as List? ?? []).map((e) => MessageReaction.fromJson(e)).toList();
      if (!mounted) return;
      setState(() {
        _messages = _messages.map((m) => m.id == msgId ? m.copyWith(reactions: newRx) : m).toList();
      });
    });

    _typingSub = SocketService.instance.onTyping.listen((ev) {
      if (ev['room_id'] != widget.room.id) return;
      if (!mounted) return;
      setState(() {
        _typingLabel = ev['is_typing'] == true ? '${ev['sender_name']} يكتب الآن...' : null;
      });
    });

    _memberSub = SocketService.instance.onMemberJoined.listen((ev) {
      if (ev['room_id'] == widget.room.id) {
        _refreshVaultMembers();
      }
    });
  }

  Future<void> _refreshVaultMembers() async {
    try {
      final v = await ApiService.instance.fetchRoomVault(widget.room.id);
      if (mounted) {
        setState(() {
          _members = (v['members'] as List? ?? []).map((e) => RoomMember.fromJson(e)).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _loadMessages() async {
    try {
      final list = await ApiService.instance.fetchMessages(widget.room.id);
      if (mounted) {
        setState(() {
          _messages = list;
          _loading = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    _msgCtrl.clear();
    final replyId = _replyTo?.id;
    setState(() {
      _sending = true;
      _replyTo = null;
      _showMentionPicker = false;
    });
    try {
      final msg = await ApiService.instance.sendMessage(widget.room.id, text, replyToId: replyId);
      if (mounted && !_messages.any((m) => m.id == msg.id)) {
        setState(() => _messages.add(msg));
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل الإرسال: $e')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _uploadFile() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    if (file.bytes == null) return;
    setState(() => _sending = true);
    try {
      final msg = await ApiService.instance.uploadFileToRoom(
        roomId: widget.room.id,
        filename: file.name,
        bytes: file.bytes!,
        caption: _msgCtrl.text.trim(),
      );
      _msgCtrl.clear();
      if (mounted && !_messages.any((m) => m.id == msg.id)) {
        setState(() => _messages.add(msg));
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل رفع الملف: $e')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Quick shortcut in a Muse DM room: pick one of your groups and send its invite link!
  Future<void> _sendGroupLinkToMuse() async {
    final rooms = await ApiService.instance.fetchRooms();
    final groups = rooms.where((r) => r.isGroup).toList();
    if (!mounted) return;
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أنشئ جروب عمل أولاً من الشاشة الرئيسية ثم ابعت رابطه هنا!')),
      );
      return;
    }

    final picked = await showModalBottomSheet<ChatRoom>(
      context: context,
      backgroundColor: AppColors.appBar,
      builder: (_) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          const Text('اختر جروب لإرسال رابطه إلى ميوز', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 10),
          ...groups.map((g) => ListTile(
                leading: Text(g.avatarEmoji, style: const TextStyle(fontSize: 22)),
                title: Text(g.name),
                subtitle: Text(g.inviteUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.pop(context, g),
              )),
        ],
      ),
    );

    if (picked != null) {
      final inviteText = picked.invitePrompt ?? 'انضم للجروب عبر الرابط: ${picked.inviteUrl}';
      await ApiService.instance.sendMessage(widget.room.id, inviteText);
    }
  }

  Future<void> _copyMusePairingPrompt() async {
    final museId = widget.room.dmMuseId;
    if (museId == null) return;
    final res = await ApiService.instance.fetchPairingPrompt(museId);
    await Clipboard.setData(ClipboardData(text: res['pairing_prompt'] ?? ''));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم نسخ برومبت الربط لميوز 📋'), backgroundColor: AppColors.emerald),
    );
  }

  void _insertMention(RoomMember m) {
    final text = _msgCtrl.text;
    final replaced = text.replaceFirst(RegExp(r'@[^\s]*$'), '@${m.handle} ');
    _msgCtrl.text = replaced;
    _msgCtrl.selection = TextSelection.fromPosition(TextPosition(offset: _msgCtrl.text.length));
    setState(() => _showMentionPicker = false);
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    _rxSub?.cancel();
    _typingSub?.cancel();
    _memberSub?.cancel();
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = ApiService.instance.currentUser;
    final subtitle = _typingLabel ??
        (widget.room.isDm
            ? (widget.room.dmMuse?.isOnline == true ? 'متصل الآن 🟢 • اضغط للمستودع' : 'اضغط لنسخ برومبت الربط أو فتح المستودع')
            : '${_members.where((m) => m.isMuse).length} ميوز • ${_members.where((m) => !m.isMuse).length} أعضاء • اضغط للمستودع');

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RoomInfoScreen(roomId: widget.room.id, roomName: widget.room.name),
              ),
            );
            _refreshVaultMembers();
          },
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: widget.room.isDm ? AppColors.museViolet : AppColors.emerald,
                child: Text(widget.room.avatarEmoji, style: const TextStyle(fontSize: 18)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.room.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (widget.room.isDm) ...[
            IconButton(
              tooltip: 'إرسال رابط جروب لميوز',
              icon: const Icon(Icons.group_add_rounded, color: AppColors.emerald),
              onPressed: _sendGroupLinkToMuse,
            ),
            IconButton(
              tooltip: 'نسخ برومبت الربط',
              icon: const Icon(Icons.link_rounded),
              onPressed: _copyMusePairingPrompt,
            ),
          ] else ...[
            IconButton(
              tooltip: 'نسخ رابط الجروب',
              icon: const Icon(Icons.share_rounded),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: widget.room.inviteUrl));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم نسخ رابط الجروب! ابعته لأي ميوز أو عضو 📋')),
                );
              },
            ),
          ],
          IconButton(
            tooltip: 'المستودع ومعلومات الغرفة',
            icon: const Icon(Icons.folder_copy_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RoomInfoScreen(roomId: widget.room.id, roomName: widget.room.name),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    itemCount: _messages.length,
                    itemBuilder: (_, i) {
                      final m = _messages[i];
                      final isMe = m.senderType == 'user' && m.senderId == me?.id;
                      return MessageBubble(
                        message: m,
                        isMe: isMe,
                        ownerId: widget.room.createdBy,
                        onReact: (emoji) => ApiService.instance.toggleReaction(m.id, emoji),
                        onReply: () => setState(() => _replyTo = m),
                      );
                    },
                  ),
          ),

          // @Mention Autocomplete Bar
          if (_showMentionPicker && _members.isNotEmpty)
            Container(
              height: 54,
              color: AppColors.appBar,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                children: _members.map((m) {
                  return Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ActionChip(
                      avatar: Text(m.isMuse ? m.avatarEmoji : '👤'),
                      label: Text('@${m.name}'),
                      onPressed: () => _insertMention(m),
                    ),
                  );
                }).toList(),
              ),
            ),

          // Reply preview bar
          if (_replyTo != null)
            Container(
              color: AppColors.appBar,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.reply, size: 18, color: AppColors.emerald),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'رد على ${_replyTo!.senderName}: ${_replyTo!.content}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => setState(() => _replyTo = null),
                  ),
                ],
              ),
            ),

          // WhatsApp-style Message Composer
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              color: AppColors.surface,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'إرفاق صورة أو ملف للمستودع',
                    onPressed: _sending ? null : _uploadFile,
                    icon: const Icon(Icons.attach_file_rounded, color: AppColors.textSecondary),
                  ),
                  IconButton(
                    tooltip: 'منشن @ لميوز أو عضو',
                    onPressed: () {
                      _msgCtrl.text = '${_msgCtrl.text}@';
                      _msgCtrl.selection = TextSelection.fromPosition(TextPosition(offset: _msgCtrl.text.length));
                      setState(() => _showMentionPicker = true);
                    },
                    icon: const Icon(Icons.alternate_email_rounded, color: AppColors.usBlue),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _msgCtrl,
                      maxLines: 4,
                      minLines: 1,
                      decoration: InputDecoration(
                        hintText: widget.room.isGroup ? 'اكتب رسالة أو اعمل @منشن لميوز...' : 'كلم ميوز مباشرة...',
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  CircleAvatar(
                    backgroundColor: AppColors.emerald,
                    child: IconButton(
                      icon: const Icon(Icons.send_rounded, color: Color(0xFF0B141A), size: 20),
                      onPressed: _sending ? null : _send,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
