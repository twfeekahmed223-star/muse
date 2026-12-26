import 'dart:async';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../services/notification_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme.dart';
import '../widgets/developer_contact_footer.dart';
import '../widgets/message_bubble.dart';
import '../widgets/muse_avatar.dart';
import 'admin_users_screen.dart';
import 'auth_screen.dart';
import 'chat_screen.dart';
import 'connect_muse_screen.dart';
import 'create_group_screen.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<ChatRoom> _rooms = [];
  int _pendingInvitesCount = 0;
  bool _loading = true;
  int _tabIndex = 0;

  StreamSubscription? _roomSub;
  StreamSubscription? _statusSub;
  StreamSubscription? _msgStatusSub;
  StreamSubscription? _inviteSub;
  Timer? _syncTimer;
  final Map<String, String> _knownLastMsgIds = {};

  @override
  void initState() {
    super.initState();
    NotificationService.instance.requestPermission();
    SocketService.instance.connect();
    _loadAll(initial: true);

    // Periodic 10s sync fallback so notifications & unread counts work even if socket drops
    _syncTimer = Timer.periodic(const Duration(seconds: 10), (_) => _syncAndNotify());

    _roomSub = SocketService.instance.onRoomUpdated.listen((ev) {
      _loadRoomsOnly();
      final lastMap = ev['last_message'];
      if (lastMap is Map) {
        final msg = ChatMessage.fromJson(Map<String, dynamic>.from(lastMap));
        final me = ApiService.instance.currentUser;
        final isFromOther = msg.senderType != 'system' && !(msg.senderType == 'user' && msg.senderId == me?.id);
        if (isFromOther) {
          _knownLastMsgIds[msg.roomId] = msg.id;
          final roomName = (ev['room_name'] ?? msg.senderName).toString();
          final roomType = (ev['room_type'] ?? 'dm').toString();
          final title = roomType == 'group' ? roomName : msg.senderName;
          final body = roomType == 'group' ? '${msg.senderName}: ${msg.content}' : msg.content;
          NotificationService.instance.showMessageNotification(
            messageId: msg.id,
            roomId: msg.roomId,
            title: title,
            body: body,
          );
        }
      }
    });
    _statusSub = SocketService.instance.onMuseStatusChanged.listen((_) => _loadRoomsOnly());
    _msgStatusSub = SocketService.instance.onMessageStatusUpdated.listen((_) => _loadRoomsOnly());
    _inviteSub = SocketService.instance.onInviteReceived.listen((ev) {
      _loadPendingInvitesCount();
      NotificationService.instance.showInviteNotification(
        inviteId: (ev['id'] ?? '').toString(),
        roomName: (ev['room_name'] ?? 'جروب').toString(),
        inviterName: (ev['invited_by_name'] ?? '').toString(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('طلب دعوة جديد إلى جروب "${ev['room_name'] ?? ''}" من ${ev['invited_by_name'] ?? ''}'),
            backgroundColor: AppColors.emeraldDark,
            action: SnackBarAction(
              label: 'عرض',
              textColor: Colors.white,
              onPressed: _openNotifications,
            ),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _roomSub?.cancel();
    _statusSub?.cancel();
    _msgStatusSub?.cancel();
    _inviteSub?.cancel();
    super.dispose();
  }

  Future<void> _loadAll({bool initial = false}) async {
    setState(() => _loading = true);
    await Future.wait([_loadRoomsOnly(recordKnown: initial), _loadPendingInvitesCount()]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _syncAndNotify() async {
    try {
      final list = await ApiService.instance.fetchRooms();
      final me = ApiService.instance.currentUser;
      for (final r in list) {
        final last = r.lastMessage;
        if (last == null) continue;
        final prevId = _knownLastMsgIds[r.id];
        _knownLastMsgIds[r.id] = last.id;
        final isFromOther = last.senderType != 'system' && !(last.senderType == 'user' && last.senderId == me?.id);
        if (prevId != null && prevId != last.id && isFromOther) {
          NotificationService.instance.showMessageNotification(
            messageId: last.id,
            roomId: r.id,
            title: r.isGroup ? r.name : last.senderName,
            body: r.isGroup ? '${last.senderName}: ${last.content}' : last.content,
          );
        }
      }
      final invites = await ApiService.instance.fetchPendingInvites();
      if (mounted) {
        setState(() {
          _rooms = list;
          _pendingInvitesCount = invites.length;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadRoomsOnly({bool recordKnown = false}) async {
    try {
      final list = await ApiService.instance.fetchRooms();
      if (recordKnown) {
        for (final r in list) {
          if (r.lastMessage != null) _knownLastMsgIds[r.id] = r.lastMessage!.id;
        }
      }
      if (mounted) setState(() => _rooms = list);
    } catch (_) {}
  }

  Future<void> _loadPendingInvitesCount() async {
    try {
      final list = await ApiService.instance.fetchPendingInvites();
      if (mounted) setState(() => _pendingInvitesCount = list.length);
    } catch (_) {}
  }

  List<ChatRoom> get _filteredRooms {
    if (_tabIndex == 1) return _rooms.where((r) => r.isDm).toList();
    if (_tabIndex == 2) return _rooms.where((r) => r.isGroup).toList();
    return _rooms;
  }

  Future<void> _openNotifications() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen()));
    _loadAll();
  }

  Future<void> _openConnectMuse() async {
    final createdDmRoomId = await Navigator.push<String?>(
      context,
      MaterialPageRoute(builder: (_) => const ConnectMuseScreen()),
    );
    await _loadRoomsOnly();
    if (createdDmRoomId != null && mounted) {
      final target = _rooms.where((r) => r.id == createdDmRoomId).firstOrNull;
      if (target != null) _openRoom(target);
    }
  }

  Future<void> _openCreateGroup() async {
    final created = await Navigator.push<ChatRoom?>(
      context,
      MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
    );
    await _loadRoomsOnly();
    if (created != null && mounted) {
      final fresh = _rooms.where((r) => r.id == created.id).firstOrNull ?? created;
      _openRoom(fresh);
    }
  }

  Future<void> _openRoom(ChatRoom room) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ChatScreen(room: room)),
    );
    _loadRoomsOnly();
  }

  Future<void> _showRoomLongPressMenu(ChatRoom room) async {
    if (!room.isDm || room.dmMuseId == null) return;
    final museId = room.dmMuseId!;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                MuseAvatar(avatarKey: room.avatarKey, radius: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(room.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ),
              ],
            ),
            const Divider(height: 22),
            ListTile(
              leading: const Icon(Icons.link_off_rounded, color: AppColors.badgeAmber),
              title: const Text('قطع الاتصال وإلغاء التوكن'),
              subtitle: const Text('يمنع البوت من إرسال أي رسائل جديدة مع الاحتفاظ بالمحادثة'),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                Navigator.pop(ctx);
                await ApiService.instance.disconnectMuse(museId);
                await _loadRoomsOnly();
                messenger.showSnackBar(
                  SnackBar(content: Text('تم قطع اتصال "${room.name}" وإلغاء توكنه بنجاح')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: AppColors.badgeRed),
              title: const Text('حذف البوت ومحادثته نهائياً', style: TextStyle(color: AppColors.badgeRed, fontWeight: FontWeight.w600)),
              subtitle: const Text('يحذف البوت من حسابك ومن كل الجروبات ويقطع اتصاله للأبد'),
              onTap: () async {
                Navigator.pop(ctx);
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (dCtx) => AlertDialog(
                    title: Text('حذف "${room.name}"؟'),
                    content: const Text('سيتم حذف البوت نهائياً وإزالته من جميع الجروبات وإبطال توكن الاتصال الخاص به.'),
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
                  await _loadRoomsOnly();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('تم حذف "${room.name}" نهائياً')),
                    );
                  }
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ApiService.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        leadingWidth: 54,
        leading: Padding(
          padding: const EdgeInsetsDirectional.only(start: 12),
          child: Center(
            child: GestureDetector(
              onTap: () async {
                final changed = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => const ProfileScreen()),
                );
                if (changed == true && mounted) setState(() {});
              },
              child: MuseAvatar(
                networkUrl: me?.avatarUrl,
                fallbackLetter: me?.displayName ?? 'U',
                radius: 19,
              ),
            ),
          ),
        ),
        title: const Text(
          'Muse Community',
          style: TextStyle(color: AppColors.emeraldDark, fontWeight: FontWeight.w800, fontSize: 20),
        ),
        actions: [
          // Admin Users Database button (ONLY visible to Admin!)
          if (me?.isAdmin == true)
            IconButton(
              tooltip: 'قاعدة بيانات المستخدمين',
              icon: const Icon(Icons.people_alt_outlined, color: AppColors.textPrimary),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AdminUsersScreen()),
              ),
            ),

          // Pending Group Invites Bell with live red badge
          IconButton(
            tooltip: 'الإشعارات وطلبات الدعوة',
            onPressed: _openNotifications,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.notifications_none_rounded, color: AppColors.textPrimary),
                if (_pendingInvitesCount > 0)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(color: AppColors.badgeRed, shape: BoxShape.circle),
                      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                      child: Text(
                        '$_pendingInvitesCount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, color: AppColors.textPrimary),
            onSelected: (v) async {
              if (v == 'profile') {
                final changed = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => const ProfileScreen()),
                );
                if (changed == true && mounted) setState(() {});
              } else if (v == 'test_notif') {
                await NotificationService.instance.sendTestNotification();
              } else if (v == 'admin') {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminUsersScreen()));
              } else if (v == 'logout') {
                SocketService.instance.disconnect();
                await ApiService.instance.logout();
                if (!context.mounted) return;
                Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const AuthScreen()));
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'profile', child: Text('تغيير صورتي واسمي')),
              const PopupMenuItem(value: 'test_notif', child: Text('تجربة الإشعارات 🔔')),
              if (me?.isAdmin == true)
                const PopupMenuItem(value: 'admin', child: Text('قاعدة بيانات المستخدمين')),
              const PopupMenuItem(value: 'logout', child: Text('تسجيل الخروج')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // WhatsApp-style soft gray filter bar
          Container(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            color: AppColors.bg,
            child: Row(
              children: [
                _filterChip(0, 'الكل'),
                const SizedBox(width: 8),
                _filterChip(1, 'الذكاء الاصطناعي (${_rooms.where((r) => r.isDm).length})'),
                const SizedBox(width: 8),
                _filterChip(2, 'الجروبات (${_rooms.where((r) => r.isGroup).length})'),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _filteredRooms.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const MuseAvatar(avatarKey: 'muse_01', radius: 40),
                              const SizedBox(height: 14),
                              const Text(
                                'ابدأ بربط أول ميوز في حسابك',
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'كل ميوز تضيفه يظهر في غرفة خاصة زي الواتساب، وتقدر تجمعهم في جروبات عمل.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
                              ),
                              const SizedBox(height: 18),
                              FilledButton.icon(
                                onPressed: _openConnectMuse,
                                icon: const Icon(Icons.link_rounded),
                                label: const Text('ربط ميوز جديد'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadAll,
                        child: ListView.separated(
                          itemCount: _filteredRooms.length,
                          separatorBuilder: (_, _) => const Divider(height: 1, indent: 78),
                          itemBuilder: (_, i) {
                            final r = _filteredRooms[i];
                            final isOnlineMuse = r.isDm && r.dmMuse?.isOnline == true;
                            final last = r.lastMessage;
                            final lastIsMe = last != null && last.senderType == 'user' && last.senderId == me?.id;

                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              leading: MuseAvatar(
                                avatarKey: r.avatarKey,
                                networkUrl: r.avatarUrl,
                                radius: 26,
                                showOnlineDot: isOnlineMuse,
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      r.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, color: AppColors.textPrimary),
                                    ),
                                  ),
                                  if (last != null)
                                    Text(
                                      _formatShortTime(last.createdAt),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: r.unreadCount > 0 ? FontWeight.w700 : FontWeight.normal,
                                        color: r.unreadCount > 0 ? AppColors.emerald : AppColors.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Row(
                                  children: [
                                    if (lastIsMe) ...[
                                      WhatsAppCheckmarks(status: last.status, size: 15),
                                      const SizedBox(width: 4),
                                    ],
                                    Expanded(
                                      child: Text(
                                        last != null
                                            ? '${last.senderType == 'system' || lastIsMe ? '' : '${last.senderName}: '}${last.content}'
                                            : (r.isDm ? 'اضغط لبدء المحادثة' : 'جروب عمل'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: r.unreadCount > 0 ? AppColors.textPrimary : AppColors.textSecondary,
                                          fontWeight: r.unreadCount > 0 ? FontWeight.w600 : FontWeight.normal,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                    if (r.unreadCount > 0) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                                        decoration: const BoxDecoration(
                                          color: AppColors.emerald,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Center(
                                          child: Text(
                                            r.unreadCount > 99 ? '99+' : '${r.unreadCount}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              onTap: () => _openRoom(r),
                              onLongPress: r.isDm ? () => _showRoomLongPressMenu(r) : null,
                            );
                          },
                        ),
                      ),
          ),
          const DeveloperContactFooter(),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'new_group',
            backgroundColor: AppColors.surfaceGray,
            foregroundColor: AppColors.textPrimary,
            elevation: 2,
            onPressed: _openCreateGroup,
            icon: const Icon(Icons.group_add_outlined),
            label: const Text('جروب جديد', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 10),
          FloatingActionButton.extended(
            heroTag: 'connect_muse',
            onPressed: _openConnectMuse,
            icon: const Icon(Icons.add_link_rounded),
            label: const Text('إضافة AI', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(int idx, String label) {
    final active = _tabIndex == idx;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          color: active ? AppColors.emeraldDark : AppColors.textSecondary,
        ),
      ),
      selected: active,
      showCheckmark: false,
      onSelected: (_) => setState(() => _tabIndex = idx),
    );
  }

  String _formatShortTime(String iso) {
    final dt = DateTime.tryParse(iso.replaceFirst(' ', 'T'));
    if (dt == null) return '';
    final local = dt.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}
