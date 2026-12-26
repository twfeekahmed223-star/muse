import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../services/notification_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme.dart';
import '../widgets/message_bubble.dart';
import '../widgets/muse_avatar.dart';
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
  final AudioRecorder _recorder = AudioRecorder();

  List<ChatMessage> _messages = [];
  List<RoomMember> _members = [];
  bool _loading = true;
  bool _sending = false;
  bool _hasText = false;
  bool _showMentionPicker = false;
  String? _typingLabel;
  ChatMessage? _replyTo;

  // Voice recording state
  bool _isRecording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;

  String _roomAvatarKey = 'muse_01';
  String _roomAvatarUrl = '';

  StreamSubscription? _msgSub;
  StreamSubscription? _statusSub;
  StreamSubscription? _rxSub;
  StreamSubscription? _typingSub;
  StreamSubscription? _memberSub;
  Timer? _typingTimeout;

  @override
  void initState() {
    super.initState();
    NotificationService.instance.activeRoomId = widget.room.id;
    _members = widget.room.members;
    _roomAvatarKey = widget.room.avatarKey;
    _roomAvatarUrl = widget.room.avatarUrl;
    SocketService.instance.joinRoom(widget.room.id);
    _loadMessages();
    _subscribeSockets();

    _msgCtrl.addListener(() {
      final t = _msgCtrl.text;
      final has = t.trim().isNotEmpty;
      final show = t.endsWith('@') || RegExp(r'(?:^|\s)@[^\s]*$').hasMatch(t);
      if (show != _showMentionPicker || has != _hasText) {
        setState(() {
          _showMentionPicker = show;
          _hasText = has;
        });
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
        if (msg.senderType == 'muse') {
          _typingLabel = null;
          _typingTimeout?.cancel();
        }
      });
      ApiService.instance.markRoomRead(widget.room.id);
      _scrollToBottom();
    });

    _statusSub = SocketService.instance.onMessageStatusUpdated.listen((ev) {
      if (ev['room_id'] != widget.room.id) return;
      final ids = Set<String>.from((ev['message_ids'] as List? ?? []).map((e) => e.toString()));
      final nextStatus = ev['status']?.toString() ?? 'delivered';
      if (!mounted) return;
      setState(() {
        _messages = _messages.map((m) => ids.contains(m.id) ? m.copyWith(status: nextStatus) : m).toList();
      });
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
      _typingTimeout?.cancel();
      if (ev['is_typing'] == true) {
        final state = ev['state'] == 'thinking' ? 'يفكر ويكتب الإجابة...' : 'يكتب الآن...';
        setState(() => _typingLabel = '${ev['sender_name']} $state');
        _scrollToBottom();
        _typingTimeout = Timer(const Duration(seconds: 25), () {
          if (mounted) setState(() => _typingLabel = null);
        });
      } else {
        setState(() => _typingLabel = null);
      }
    });

    _memberSub = SocketService.instance.onMemberJoined.listen((ev) {
      if (ev['room_id'] == widget.room.id) _refreshVaultMembers();
    });
  }

  Future<void> _refreshVaultMembers() async {
    try {
      final v = await ApiService.instance.fetchRoomVault(widget.room.id);
      if (mounted) {
        final r = v['room'] as Map<String, dynamic>?;
        setState(() {
          _members = (v['members'] as List? ?? []).map((e) => RoomMember.fromJson(e)).toList();
          if (r != null) {
            _roomAvatarKey = (r['avatar_key'] ?? _roomAvatarKey).toString();
            _roomAvatarUrl = (r['avatar_url'] ?? '').toString();
          }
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
          _scrollCtrl.position.maxScrollExtent + 140,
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
      _hasText = false;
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

  Future<void> _startVoiceRecord() async {
    if (kIsWeb) {
      await _uploadFile(fileType: FileType.audio, defaultCaption: 'رسالة صوتية');
      return;
    }
    try {
      final allowed = await _recorder.hasPermission();
      if (!allowed) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('يرجى السماح بصلاحية الميكروفون لتسجيل رسالة صوتية')),
          );
        }
        return;
      }
      final dir = await getTemporaryDirectory();
      final outPath = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 22050),
        path: outPath,
      );
      _recordTimer?.cancel();
      setState(() {
        _isRecording = true;
        _recordSeconds = 0;
      });
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recordSeconds += 1);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر بدء التسجيل: $e')));
      }
    }
  }

  Future<void> _cancelVoiceRecord() async {
    _recordTimer?.cancel();
    try {
      final path = await _recorder.stop();
      if (path != null) {
        final f = File(path);
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
    if (mounted) setState(() => _isRecording = false);
  }

  Future<void> _stopAndSendVoice() async {
    _recordTimer?.cancel();
    setState(() {
      _isRecording = false;
      _sending = true;
    });
    try {
      final path = await _recorder.stop();
      if (path == null) return;
      final file = File(path);
      if (!await file.exists()) return;
      final bytes = await file.readAsBytes();
      final msg = await ApiService.instance.uploadFileToRoom(
        roomId: widget.room.id,
        filename: 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a',
        bytes: bytes,
        caption: 'رسالة صوتية',
      );
      try {
        await file.delete();
      } catch (_) {}
      if (mounted && !_messages.any((m) => m.id == msg.id)) {
        setState(() => _messages.add(msg));
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل إرسال الصوت: $e')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _uploadFile({FileType fileType = FileType.any, String defaultCaption = ''}) async {
    final result = await FilePicker.platform.pickFiles(
      type: fileType,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    Uint8List? bytes = file.bytes;
    if (bytes == null && file.path != null && !kIsWeb) {
      bytes = await File(file.path!).readAsBytes();
    }
    if (bytes == null) return;
    setState(() => _sending = true);
    try {
      final msg = await ApiService.instance.uploadFileToRoom(
        roomId: widget.room.id,
        filename: file.name,
        bytes: bytes,
        caption: _msgCtrl.text.trim().isNotEmpty ? _msgCtrl.text.trim() : defaultCaption,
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

  void _showAttachmentPickerSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _attachOption(ctx, Icons.photo_library_rounded, 'صورة', AppColors.emerald, () => _uploadFile(fileType: FileType.image)),
            _attachOption(ctx, Icons.videocam_rounded, 'فيديو', AppColors.badgeBlue, () => _uploadFile(fileType: FileType.video)),
            _attachOption(ctx, Icons.audiotrack_rounded, 'صوت', AppColors.badgeAmber, () => _uploadFile(fileType: FileType.audio, defaultCaption: 'رسالة صوتية')),
            _attachOption(ctx, Icons.insert_drive_file_rounded, 'ملف', const Color(0xFF7C3AED), () => _uploadFile(fileType: FileType.any)),
          ],
        ),
      ),
    );
  }

  Widget _attachOption(BuildContext ctx, IconData icon, String label, Color color, VoidCallback onPick) {
    return InkWell(
      onTap: () {
        Navigator.pop(ctx);
        onPick();
      },
      borderRadius: BorderRadius.circular(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: color.withValues(alpha: 0.14),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(height: 6),
          Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Future<void> _sendGroupLinkToMuse() async {
    final rooms = await ApiService.instance.fetchRooms();
    final groups = rooms.where((r) => r.isGroup).toList();
    if (!mounted) return;
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أنشئ جروب عمل أولاً من الشاشة الرئيسية ثم ابعت دعوته هنا')),
      );
      return;
    }

    final picked = await showModalBottomSheet<ChatRoom>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          const Text('اختر جروب لدعوة الـ AI إليه', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
          const SizedBox(height: 10),
          ...groups.map((g) => ListTile(
                leading: MuseAvatar(avatarKey: g.avatarKey, networkUrl: g.avatarUrl, radius: 20),
                title: Text(g.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('الكود: ${g.inviteCode}', style: const TextStyle(fontSize: 12)),
                onTap: () => Navigator.pop(context, g),
              )),
        ],
      ),
    );

    if (picked != null) {
      final inviteText = picked.invitePrompt ?? 'انضم للجروب بالكود: ${picked.inviteCode}';
      await ApiService.instance.sendMessage(widget.room.id, inviteText);
    }
  }

  Future<void> _showMusePairingSheet() async {
    final museId = widget.room.dmMuseId;
    if (museId == null) return;
    final res = await ApiService.instance.fetchPairingPrompt(museId);
    if (!mounted) return;
    final webhookCtrl = TextEditingController(text: (res['muse']?['webhook_url'] ?? '').toString());
    final apiKeyCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('إعدادات الاتصال الفوري و Webhook', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 12),
              TextField(
                controller: webhookCtrl,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'Webhook URL (تنبيه فوري عند أي رسالة)',
                  hintText: 'https://...',
                  prefixIcon: Icon(Icons.webhook_rounded),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: apiKeyCtrl,
                textDirection: TextDirection.ltr,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: res['muse']?['has_api_key'] == true
                      ? 'تغيير API Key (مربوط حالياً ✅)'
                      : 'API Key مباشر (رد فوري 2-5 ثواني)',
                  hintText: 'AIza... أو sk-...',
                  prefixIcon: const Icon(Icons.bolt_rounded),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await ApiService.instance.updateMuseConfig(
                          museId,
                          webhookUrl: webhookCtrl.text.trim(),
                          aiApiKey: apiKeyCtrl.text.trim().isNotEmpty ? apiKeyCtrl.text.trim() : null,
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        messenger.showSnackBar(
                          const SnackBar(content: Text('تم حفظ إعدادات Webhook / API الفوري ✅'), backgroundColor: AppColors.emeraldDark),
                        );
                      },
                      child: const Text('حفظ Webhook / API'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        final ping = await ApiService.instance.testMuseWebhook(museId, webhookCtrl.text.trim());
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(ping['ok'] == true
                                ? 'الـ Webhook استجاب بنجاح (${ping['status']} — ${ping['latency_ms']}ms) ✅'
                                : 'الـ Webhook رجّع خطأ ${ping['status']}'),
                          ),
                        );
                      } catch (e) {
                        messenger.showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
                      }
                    },
                    child: const Text('اختبار'),
                  ),
                ],
              ),
              const Divider(height: 22),
              FilledButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await Clipboard.setData(ClipboardData(text: res['pairing_prompt'] ?? ''));
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  messenger.showSnackBar(
                    const SnackBar(content: Text('تم نسخ برومبت الربط بالكامل'), backgroundColor: AppColors.emeraldDark),
                  );
                },
                icon: const Icon(Icons.copy_all_rounded),
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
                label: const Text('1) نسخ برومبت الربط'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await Clipboard.setData(ClipboardData(text: res['secret_token'] ?? ''));
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  messenger.showSnackBar(
                    const SnackBar(content: Text('تم نسخ التوكن السري للنافذة الآمنة'), backgroundColor: AppColors.emeraldDark),
                  );
                },
                icon: const Icon(Icons.key_rounded),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
                label: const Text('2) نسخ التوكن السري (للنافذة الآمنة)'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await Clipboard.setData(ClipboardData(text: res['mcp_connector_url'] ?? ''));
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('تم نسخ رابط MCP الجاهز — الصقه في Claude أو Antigravity'),
                      backgroundColor: AppColors.emeraldDark,
                    ),
                  );
                },
                icon: const Icon(Icons.extension_outlined),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.badgeBlue,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                label: const Text('3) نسخ رابط MCP الجاهز (Claude / Antigravity)'),
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await ApiService.instance.disconnectMuse(museId);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  messenger.showSnackBar(
                    const SnackBar(content: Text('تم قطع الاتصال وإلغاء التوكن')),
                  );
                },
                icon: const Icon(Icons.link_off_rounded, color: AppColors.badgeAmber, size: 18),
                label: const Text('قطع الاتصال (إيقاف البوت بدون حذف الشات)', style: TextStyle(color: AppColors.badgeAmber)),
              ),
              TextButton.icon(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final messenger = ScaffoldMessenger.of(context);
                  Navigator.pop(ctx);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (dCtx) => AlertDialog(
                      title: Text('حذف "${widget.room.name}" نهائياً؟'),
                      content: const Text('سيتم حذف البوت وإزالته من جميع الجروبات وقطع اتصاله نهائياً.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('إلغاء')),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: AppColors.badgeRed),
                          onPressed: () => Navigator.pop(dCtx, true),
                          child: const Text('حذف نهائي'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await ApiService.instance.deleteMuse(museId);
                    messenger.showSnackBar(SnackBar(content: Text('تم حذف "${widget.room.name}" نهائياً')));
                    navigator.pop();
                  }
                },
                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.badgeRed, size: 18),
                label: const Text('حذف البوت ومحادثته نهائياً', style: TextStyle(color: AppColors.badgeRed)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _insertMention(RoomMember m) {
    final text = _msgCtrl.text;
    final replaced = text.replaceFirst(RegExp(r'@[^\s]*$'), '@${m.handle} ');
    _msgCtrl.text = replaced;
    _msgCtrl.selection = TextSelection.fromPosition(TextPosition(offset: _msgCtrl.text.length));
    setState(() => _showMentionPicker = false);
  }

  RoomMember? _findSenderMember(ChatMessage m) {
    for (final mem in _members) {
      if (mem.type == m.senderType && mem.id == m.senderId) return mem;
    }
    return null;
  }

  String _formatRecordDuration(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    if (NotificationService.instance.activeRoomId == widget.room.id) {
      NotificationService.instance.activeRoomId = null;
    }
    _recordTimer?.cancel();
    _recorder.dispose();
    _typingTimeout?.cancel();
    _msgSub?.cancel();
    _statusSub?.cancel();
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
    final isTyping = _typingLabel != null;
    final subtitle = _typingLabel ??
        (widget.room.isDm
            ? (widget.room.dmMuse?.isOnline == true ? 'متصل الآن' : 'اضغط لعرض التفاصيل والربط')
            : '${_members.length} عضو • اضغط لمعلومات الجروب');

    return Scaffold(
      backgroundColor: AppColors.chatCanvas,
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
              MuseAvatar(
                avatarKey: _roomAvatarKey,
                networkUrl: _roomAvatarUrl,
                radius: 20,
                showOnlineDot: widget.room.isDm && widget.room.dmMuse?.isOnline == true,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.room.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: isTyping ? AppColors.emerald : AppColors.textSecondary,
                        fontWeight: isTyping ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (widget.room.isDm) ...[
            IconButton(
              tooltip: 'دعوة لجروب',
              icon: const Icon(Icons.group_add_outlined, color: AppColors.emeraldDark),
              onPressed: _sendGroupLinkToMuse,
            ),
            IconButton(
              tooltip: 'برومبت الربط والتوكن',
              icon: const Icon(Icons.vpn_key_outlined, color: AppColors.textPrimary),
              onPressed: _showMusePairingSheet,
            ),
          ],
          IconButton(
            tooltip: 'معلومات الغرفة والوسائط',
            icon: const Icon(Icons.info_outline_rounded, color: AppColors.textPrimary),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RoomInfoScreen(roomId: widget.room.id, roomName: widget.room.name),
                ),
              );
              _refreshVaultMembers();
            },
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
                    itemCount: _messages.length + (isTyping ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (isTyping && i == _messages.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 3)],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.emerald),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _typingLabel!,
                                    style: const TextStyle(color: AppColors.emeraldDark, fontSize: 12.5, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      final m = _messages[i];
                      final isMe = m.senderType == 'user' && m.senderId == me?.id;
                      final senderMem = _findSenderMember(m);
                      return MessageBubble(
                        message: m,
                        isMe: isMe,
                        isGroup: widget.room.isGroup,
                        senderAvatarKey: senderMem?.avatarKey,
                        senderAvatarUrl: senderMem?.avatarUrl,
                        onReact: (emoji) => ApiService.instance.toggleReaction(m.id, emoji),
                        onReply: () => setState(() => _replyTo = m),
                      );
                    },
                  ),
          ),

          if (_showMentionPicker && _members.isNotEmpty)
            Container(
              height: 52,
              color: Colors.white,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                children: _members.map((m) {
                  return Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ActionChip(
                      avatar: m.isMuse
                          ? MuseAvatar(avatarKey: m.avatarKey, networkUrl: m.avatarUrl, radius: 12)
                          : MuseAvatar(networkUrl: m.avatarUrl, fallbackLetter: m.name, radius: 12),
                      label: Text('@${m.name}'),
                      onPressed: () => _insertMention(m),
                    ),
                  );
                }).toList(),
              ),
            ),

          if (_replyTo != null)
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Row(
                children: [
                  Container(width: 3, height: 28, color: AppColors.emerald),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${_replyTo!.senderName}: ${_replyTo!.content}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _replyTo = null)),
                ],
              ),
            ),

          // WhatsApp Light Composer Bar with Voice Note Recorder!
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              color: AppColors.chatCanvas,
              child: _isRecording
                  ? Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 4)],
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'إلغاء التسجيل',
                            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.badgeRed),
                            onPressed: _cancelVoiceRecord,
                          ),
                          const Icon(Icons.fiber_manual_record, color: AppColors.badgeRed, size: 14),
                          const SizedBox(width: 6),
                          Text(
                            'جاري التسجيل... ${_formatRecordDuration(_recordSeconds)}',
                            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                          ),
                          const Spacer(),
                          CircleAvatar(
                            radius: 21,
                            backgroundColor: AppColors.emerald,
                            child: IconButton(
                              tooltip: 'إرسال الصوت',
                              icon: const Icon(Icons.send_rounded, color: Colors.white, size: 19),
                              onPressed: _stopAndSendVoice,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(24),
                              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 3)],
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  tooltip: 'منشن @',
                                  onPressed: () {
                                    _msgCtrl.text = '${_msgCtrl.text}@';
                                    _msgCtrl.selection = TextSelection.fromPosition(TextPosition(offset: _msgCtrl.text.length));
                                    setState(() => _showMentionPicker = true);
                                  },
                                  icon: const Icon(Icons.alternate_email_rounded, color: AppColors.textSecondary, size: 21),
                                ),
                                Expanded(
                                  child: TextField(
                                    controller: _msgCtrl,
                                    maxLines: 4,
                                    minLines: 1,
                                    decoration: InputDecoration(
                                      hintText: widget.room.isGroup ? 'مراسلة الجروب...' : 'مراسلة...',
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      filled: false,
                                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                                    ),
                                    onSubmitted: (_) => _send(),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'إرفاق صورة / فيديو / صوت / ملف',
                                  onPressed: _sending ? null : _showAttachmentPickerSheet,
                                  icon: const Icon(Icons.attach_file_rounded, color: AppColors.textSecondary, size: 22),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        CircleAvatar(
                          radius: 23,
                          backgroundColor: AppColors.emerald,
                          child: IconButton(
                            tooltip: _hasText ? 'إرسال' : 'تسجيل رسالة صوتية',
                            icon: Icon(
                              _hasText ? Icons.send_rounded : Icons.mic_rounded,
                              color: Colors.white,
                              size: 21,
                            ),
                            onPressed: _sending ? null : (_hasText ? _send : _startVoiceRecord),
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
