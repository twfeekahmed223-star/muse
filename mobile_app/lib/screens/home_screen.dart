import 'dart:async';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme.dart';
import 'admin_users_screen.dart';
import 'auth_screen.dart';
import 'chat_screen.dart';
import 'connect_muse_screen.dart';
import 'create_group_screen.dart';
import 'railway_server_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<ChatRoom> _rooms = [];
  ServerRegionInfo? _region;
  bool _loading = true;
  int _tabIndex = 0;

  StreamSubscription? _roomSub;
  StreamSubscription? _statusSub;

  @override
  void initState() {
    super.initState();
    SocketService.instance.connect();
    _loadAll();

    _roomSub = SocketService.instance.onRoomUpdated.listen((_) => _loadRoomsOnly());
    _statusSub = SocketService.instance.onMuseStatusChanged.listen((_) => _loadRoomsOnly());
  }

  @override
  void dispose() {
    _roomSub?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    await Future.wait([_loadRoomsOnly(), _checkRegion()]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadRoomsOnly() async {
    try {
      final list = await ApiService.instance.fetchRooms();
      if (mounted) setState(() => _rooms = list);
    } catch (_) {}
  }

  Future<void> _checkRegion() async {
    try {
      final info = await ApiService.instance.checkServerRegion();
      if (mounted) setState(() => _region = info);
    } catch (_) {}
  }

  List<ChatRoom> get _filteredRooms {
    if (_tabIndex == 1) return _rooms.where((r) => r.isDm).toList();
    if (_tabIndex == 2) return _rooms.where((r) => r.isGroup).toList();
    return _rooms;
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

  @override
  Widget build(BuildContext context) {
    final me = ApiService.instance.currentUser;
    final isUs = _region?.isUsServer == true;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Muse Community', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            Text(
              '${me?.isAdmin == true ? '👑 ' : ''}${me?.displayName ?? ''} (@${me?.username ?? ''})',
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          // Simple 1-tap Users Database Button for Admin!
          if (me?.isAdmin == true)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 3),
              child: InkWell(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AdminUsersScreen()),
                ),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.warning.withValues(alpha: 0.7)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.people_alt_rounded, size: 15, color: AppColors.warning),
                      SizedBox(width: 4),
                      Text(
                        'المستخدمين',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.warning),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Clean Railway US status badge (no proxy clutter)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 3),
            child: InkWell(
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const RailwayServerScreen()),
                );
                _checkRegion();
              },
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: isUs ? AppColors.emerald.withValues(alpha: 0.2) : AppColors.usBlue.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: isUs ? AppColors.emerald : AppColors.usBlue, width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('🇺🇸', style: TextStyle(fontSize: 12.5)),
                    const SizedBox(width: 3),
                    Text(
                      isUs ? 'US' : 'Server',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isUs ? AppColors.emerald : AppColors.usBlue,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'admin') {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminUsersScreen()));
              } else if (v == 'server') {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => const RailwayServerScreen()));
                _checkRegion();
              } else if (v == 'logout') {
                SocketService.instance.disconnect();
                await ApiService.instance.logout();
                if (!context.mounted) return;
                Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const AuthScreen()));
              }
            },
            itemBuilder: (_) => [
              if (me?.isAdmin == true)
                const PopupMenuItem(value: 'admin', child: Text('👥 قاعدة بيانات المستخدمين (الأدمن)')),
              const PopupMenuItem(value: 'server', child: Text('🇺🇸 إعدادات سيرفر Railway')),
              const PopupMenuItem(value: 'logout', child: Text('تسجيل الخروج / تبديل حساب')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: AppColors.surface,
            child: Row(
              children: [
                _filterChip(0, 'الكل (${_rooms.length})'),
                const SizedBox(width: 8),
                _filterChip(1, '✨ ميوز (${_rooms.where((r) => r.isDm).length})'),
                const SizedBox(width: 8),
                _filterChip(2, '👥 الجروبات (${_rooms.where((r) => r.isGroup).length})'),
              ],
            ),
          ),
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
                              const Text('✨', style: TextStyle(fontSize: 48)),
                              const SizedBox(height: 12),
                              const Text(
                                'ابدأ بربط أول ميوز في حسابك!',
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'كل ميوز هتضيفه هيبقى ليه غرفة خاصة زي الواتساب، وتقدر تجمعهم في جروبات شغل برابط دعوة.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppColors.textSecondary),
                              ),
                              const SizedBox(height: 20),
                              FilledButton.icon(
                                onPressed: _openConnectMuse,
                                icon: const Icon(Icons.link_rounded),
                                label: const Text('ربط ميوز جديد الآن'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadAll,
                        child: ListView.separated(
                          itemCount: _filteredRooms.length,
                          separatorBuilder: (_, _) => const Divider(height: 1, indent: 76, color: AppColors.border),
                          itemBuilder: (_, i) {
                            final r = _filteredRooms[i];
                            final isOnlineMuse = r.isDm && r.dmMuse?.isOnline == true;
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              leading: Stack(
                                children: [
                                  CircleAvatar(
                                    radius: 25,
                                    backgroundColor: r.isDm ? AppColors.museViolet : AppColors.emerald,
                                    child: Text(r.avatarEmoji, style: const TextStyle(fontSize: 22)),
                                  ),
                                  if (isOnlineMuse)
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: Container(
                                        width: 13,
                                        height: 13,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF22C55E),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: AppColors.bg, width: 2),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      r.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                                    ),
                                  ),
                                  if (r.isGroup)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.appBar,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '✨${r.museCount} 👤${r.humanCount}',
                                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  r.lastMessage != null
                                      ? '${r.lastMessage!.senderType == 'system' ? '' : '${r.lastMessage!.senderName}: '}${r.lastMessage!.content}'
                                      : (r.isDm ? 'اضغط لبدء المحادثة مع ميوز' : 'جروب عمل جديد'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                                ),
                              ),
                              onTap: () => _openRoom(r),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'new_group',
            backgroundColor: AppColors.appBar,
            foregroundColor: AppColors.textPrimary,
            onPressed: _openCreateGroup,
            icon: const Icon(Icons.group_add_rounded),
            label: const Text('جروب جديد'),
          ),
          const SizedBox(height: 10),
          FloatingActionButton.extended(
            heroTag: 'connect_muse',
            onPressed: _openConnectMuse,
            icon: const Icon(Icons.link_rounded),
            label: const Text('ربط ميوز'),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(int idx, String label) {
    final active = _tabIndex == idx;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: active ? FontWeight.bold : FontWeight.normal)),
      selected: active,
      selectedColor: AppColors.emerald.withValues(alpha: 0.25),
      onSelected: (_) => setState(() => _tabIndex = idx),
    );
  }
}
