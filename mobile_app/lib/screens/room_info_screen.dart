import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/media_viewer_screen.dart';
import '../widgets/muse_avatar.dart';

class RoomInfoScreen extends StatefulWidget {
  final String roomId;
  final String roomName;

  const RoomInfoScreen({super.key, required this.roomId, required this.roomName});

  @override
  State<RoomInfoScreen> createState() => _RoomInfoScreenState();
}

class _RoomInfoScreenState extends State<RoomInfoScreen> {
  Map<String, dynamic>? _vault;
  List<MuseAgent> _myMuses = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final v = await ApiService.instance.fetchRoomVault(widget.roomId);
      final muses = await ApiService.instance.fetchMuses();
      if (mounted) {
        setState(() {
          _vault = v;
          _myMuses = muses;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copyInviteCode() async {
    final code = _vault?['room']?['invite_code'] ?? '';
    final url = _vault?['room']?['invite_url'] ?? '';
    if (code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: 'كود الدعوة: $code\n$url'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم نسخ كود ورابط الدعوة'), backgroundColor: AppColors.emeraldDark),
    );
  }

  Future<void> _resetInviteLink() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('تغيير رابط الدعوة'),
        content: const Text(
          'سيتم إلغاء الرابط والكود القديمين وتوليد كود جديد فوراً.\nالأعضاء والميوز الموجودون حالياً سيبقون ثابتين داخل الجروب ولن يتأثروا.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تغيير الرابط')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ApiService.instance.resetGroupInviteLink(widget.roomId);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تغيير رابط الدعوة بنجاح'), backgroundColor: AppColors.emeraldDark),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  Future<void> _inviteHumanDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('دعوة شخص للجروب'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'سيتم إرسال إشعار دعوة للشخص ليقبل أو يرفض الانضمام.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'اسم المستخدم أو الإيميل',
                hintText: 'ahmed',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إرسال الدعوة')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      try {
        final res = await ApiService.instance.inviteMemberToRoom(
          widget.roomId,
          memberType: 'user',
          username: ctrl.text.trim(),
        );
        await _load();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res['message'] ?? 'تم إرسال طلب الدعوة'), backgroundColor: AppColors.emeraldDark),
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
          );
        }
      }
    }
  }

  Future<void> _addMyMuseDialog() async {
    final existingIds = (_vault?['members'] as List? ?? [])
        .where((m) => m['type'] == 'muse')
        .map((m) => m['id'].toString())
        .toSet();
    final available = _myMuses.where((m) => !existingIds.contains(m.id)).toList();

    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('كل الميوز المضافين في حسابك موجودون بالفعل في هذا الجروب')),
      );
      return;
    }

    final picked = await showModalBottomSheet<MuseAgent>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          const Text('اختر AI من حسابك لإضافته للجروب', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
          const SizedBox(height: 10),
          ...available.map((m) => ListTile(
                leading: MuseAvatar(avatarKey: m.avatarKey, networkUrl: m.avatarUrl, radius: 20, showOnlineDot: m.isOnline),
                title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(m.isOnline ? 'متصل الآن' : 'في انتظار الربط'),
                onTap: () => Navigator.pop(context, m),
              )),
        ],
      ),
    );

    if (picked != null) {
      try {
        await ApiService.instance.inviteMemberToRoom(
          widget.roomId,
          memberType: 'muse',
          memberId: picked.id,
        );
        await _load();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
          );
        }
      }
    }
  }

  /// Long-Press on a member -> WhatsApp-style Roles & Permissions Sheet!
  void _showMemberActionsSheet(
    RoomMember member,
    String myRole,
    List<RoomMember> myOwnedMusesInRoom,
    List<Map<String, dynamic>> delegations,
  ) {
    final me = ApiService.instance.currentUser;
    if (member.id == me?.id) return;

    final canManageRoles =
        !member.isMuse && member.role != 'owner' && (myRole == 'owner' || (myRole == 'admin' && member.role != 'admin'));
    final canRemove = (myRole == 'owner' || myRole == 'admin') && member.role != 'owner' ||
        (member.isMuse && member.ownerId == me?.id);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                member.isMuse
                    ? MuseAvatar(avatarKey: member.avatarKey, radius: 22)
                    : MuseAvatar(networkUrl: member.avatarUrl, fallbackLetter: member.name, radius: 22),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(member.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    Text(member.roleLabelAr, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5)),
                  ],
                ),
              ],
            ),
            const Divider(height: 22),
            if (canManageRoles) ...[
              if (myRole == 'owner' && member.role != 'admin')
                ListTile(
                  leading: const Icon(Icons.admin_panel_settings_outlined, color: AppColors.emeraldDark),
                  title: const Text('تعيين كـ مشرف'),
                  subtitle: const Text('يمكنه دعوة أشخاص وتعيين مضيفين وتغيير الرابط'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await ApiService.instance.setRoomMemberRole(widget.roomId, member.id, 'admin');
                    await _load();
                  },
                ),
              if (member.role != 'host')
                ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined, color: AppColors.badgeBlue),
                  title: const Text('تعيين كـ مضيف'),
                  subtitle: const Text('يُسمح له بإضافة الميوز المضافين في حسابه إلى هذا الجروب'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await ApiService.instance.setRoomMemberRole(widget.roomId, member.id, 'host');
                    await _load();
                  },
                ),
              if (member.role != 'member')
                ListTile(
                  leading: const Icon(Icons.person_outline, color: AppColors.textSecondary),
                  title: const Text('إرجاع لعضو عادي'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await ApiService.instance.setRoomMemberRole(widget.roomId, member.id, 'member');
                    await _load();
                  },
                ),
            ],

            // Owner delegation switches for my Muses in this group
            if (myOwnedMusesInRoom.isNotEmpty && !(member.isMuse && member.ownerId == me?.id)) ...[
              const Padding(
                padding: EdgeInsets.only(top: 6, bottom: 4),
                child: Text('صلاحية الاستماع للميوز بتوعك:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ),
              ...myOwnedMusesInRoom.map((ownedMuse) {
                final isAllowed = delegations.any((d) =>
                    d['muse_id'] == ownedMuse.id &&
                    d['delegate_type'] == member.type &&
                    d['delegate_id'] == member.id &&
                    (d['can_command'] == 1 || d['can_command'] == true));
                return SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('اسمح لـ "${ownedMuse.name}" يسمع كلام ${member.name}', style: const TextStyle(fontSize: 13)),
                  value: isAllowed,
                  onChanged: (val) async {
                    Navigator.pop(ctx);
                    await ApiService.instance.setDelegation(
                      roomId: widget.roomId,
                      museId: ownedMuse.id,
                      delegateType: member.type,
                      delegateId: member.id,
                      canCommand: val,
                    );
                    await _load();
                  },
                );
              }),
            ],

            if (canRemove) ...[
              const Divider(),
              ListTile(
                leading: const Icon(Icons.remove_circle_outline, color: AppColors.badgeRed),
                title: Text('إزالة ${member.name} من الجروب', style: const TextStyle(color: AppColors.badgeRed)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await ApiService.instance.removeRoomMember(widget.roomId, member.type, member.id);
                  await _load();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showChangeRoomAvatarSheet(String currentKey) async {
    String selectedKey = currentKey;
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('تغيير الصورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
                  if (res == null || res.files.isEmpty) return;
                  final f = res.files.first;
                  Uint8List? bytes = f.bytes;
                  if (bytes == null && f.path != null && !kIsWeb) {
                    bytes = await File(f.path!).readAsBytes();
                  }
                  if (bytes == null) return;
                  if (ctx.mounted) Navigator.pop(ctx);
                  await ApiService.instance.uploadRoomAvatar(widget.roomId, f.name, bytes);
                  await _load();
                },
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('اختيار صورة من معرض الهاتف'),
              ),
              const SizedBox(height: 14),
              const Text('أو اختر أفاتار جاهز:', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
              const SizedBox(height: 8),
              MuseAvatarPicker(
                selectedKey: selectedKey,
                onSelected: (k) async {
                  setS(() => selectedKey = k);
                  Navigator.pop(ctx);
                  await ApiService.instance.updateRoomAvatarKey(widget.roomId, k);
                  await _load();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final room = _vault?['room'] as Map<String, dynamic>?;
    final myRole = (_vault?['my_role'] ?? 'member').toString();
    final isGroup = room?['type'] == 'group';
    final members = (_vault?['members'] as List? ?? []).map((e) => RoomMember.fromJson(e)).toList();
    final pendingInvites = (_vault?['pending_invites'] as List? ?? []).cast<Map<String, dynamic>>();
    final media = (_vault?['media'] as List? ?? []).map((e) => MediaAttachment.fromJson(e)).toList();
    final files = (_vault?['files'] as List? ?? []).map((e) => MediaAttachment.fromJson(e)).toList();
    final links = (_vault?['links'] as List? ?? []).cast<Map<String, dynamic>>();
    final delegations = (_vault?['delegations'] as List? ?? []).cast<Map<String, dynamic>>();

    final me = ApiService.instance.currentUser;
    final myOwnedMusesInRoom = members.where((m) => m.isMuse && m.ownerId == me?.id).toList();
    final canInviteHuman = isGroup && (myRole == 'owner' || myRole == 'admin');
    final canAddMuse = isGroup && (myRole == 'owner' || myRole == 'admin' || myRole == 'host');

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: AppColors.surfaceGray,
        appBar: AppBar(
          title: Text(room?['name'] ?? widget.roomName),
          bottom: const TabBar(
            labelColor: AppColors.emeraldDark,
            unselectedLabelColor: AppColors.textSecondary,
            indicatorColor: AppColors.emerald,
            tabs: [
              Tab(text: 'الأعضاء'),
              Tab(text: 'الوسائط'),
              Tab(text: 'الملفات'),
              Tab(text: 'الروابط'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  // TAB 1: Polished WhatsApp Members & Roles Tab
                  ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      // Centered WhatsApp-style Group Header Card
                      Container(
                        color: Colors.white,
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
                        child: Column(
                          children: [
                            GestureDetector(
                              onTap: (myRole == 'owner' || myRole == 'admin')
                                  ? () => _showChangeRoomAvatarSheet((room?['avatar_key'] ?? 'muse_01').toString())
                                  : null,
                              child: Stack(
                                children: [
                                  MuseAvatar(
                                    avatarKey: room?['avatar_key'] ?? 'muse_01',
                                    networkUrl: room?['avatar_url'],
                                    radius: 44,
                                  ),
                                  if (myRole == 'owner' || myRole == 'admin')
                                    const Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: CircleAvatar(
                                        radius: 15,
                                        backgroundColor: AppColors.emerald,
                                        child: Icon(Icons.camera_alt_outlined, color: Colors.white, size: 16),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              room?['name'] ?? widget.roomName,
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                            ),
                            if ((room?['description'] ?? '').toString().isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                room!['description'],
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
                              ),
                            ],
                            const SizedBox(height: 6),
                            Text(
                              '${members.length} مشارك',
                              style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                            ),
                            if (isGroup) ...[
                              const SizedBox(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                children: [
                                  if (canInviteHuman)
                                    _actionButton(Icons.person_add_alt_1_outlined, 'دعوة شخص', _inviteHumanDialog),
                                  if (canAddMuse)
                                    _actionButton(Icons.smart_toy_outlined, 'إضافة AI', _addMyMuseDialog),
                                  _actionButton(Icons.copy_rounded, 'كود الدعوة', _copyInviteCode),
                                  if (canInviteHuman)
                                    _actionButton(Icons.refresh_rounded, 'تغيير الرابط', _resetInviteLink),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),

                      if (isGroup) ...[
                        const SizedBox(height: 10),
                        Container(
                          color: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            children: [
                              const Icon(Icons.vpn_key_outlined, color: AppColors.emeraldDark, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('كود الانضمام الحالي', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                    Text(
                                      room?['invite_code'] ?? '',
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, letterSpacing: 1),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton(onPressed: _copyInviteCode, child: const Text('نسخ')),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 10),
                      Container(
                        color: Colors.white,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('الأعضاء (${members.length})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                                  if (isGroup)
                                    const Text(
                                      'اضغط مطولاً لتغيير الصلاحية',
                                      style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                                    ),
                                ],
                              ),
                            ),
                            ...members.map((m) {
                              final isMe = m.id == me?.id;
                              return ListTile(
                                leading: m.isMuse
                                    ? MuseAvatar(avatarKey: m.avatarKey, networkUrl: m.avatarUrl, radius: 22, showOnlineDot: m.isOnline)
                                    : MuseAvatar(networkUrl: m.avatarUrl, fallbackLetter: m.name, radius: 22),
                                title: Text(
                                  isMe ? '${m.name} (أنت)' : m.name,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                                ),
                                subtitle: Text(
                                  m.isMuse ? 'المالك: ${m.ownerName ?? ''}' : '@${m.handle}',
                                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                                ),
                                trailing: _roleBadge(m),
                                onLongPress: () => _showMemberActionsSheet(m, myRole, myOwnedMusesInRoom, delegations),
                                onTap: isMe ? null : () => _showMemberActionsSheet(m, myRole, myOwnedMusesInRoom, delegations),
                              );
                            }),
                          ],
                        ),
                      ),

                      if (pendingInvites.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          color: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                child: Text(
                                  'دعوات بانتظار القبول (${pendingInvites.length})',
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: AppColors.textSecondary),
                                ),
                              ),
                              ...pendingInvites.map((inv) => ListTile(
                                    dense: true,
                                    leading: const CircleAvatar(
                                      radius: 18,
                                      backgroundColor: AppColors.surfaceGray,
                                      child: Icon(Icons.hourglass_top_rounded, size: 18, color: AppColors.badgeAmber),
                                    ),
                                    title: Text(inv['invited_name'] ?? ''),
                                    subtitle: Text('@${inv['invited_username'] ?? ''} • بانتظار الموافقة'),
                                  )),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),

                  // TAB 2: Clean Media Gallery Grid with Full-Screen Zoom
                  media.isEmpty
                      ? _emptyVault(Icons.photo_library_outlined, 'لا توجد صور أو وسائط مشاركة بعد')
                      : GridView.builder(
                          padding: const EdgeInsets.all(8),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 6,
                            mainAxisSpacing: 6,
                          ),
                          itemCount: media.length,
                          itemBuilder: (_, i) {
                            final item = media[i];
                            final url = ApiService.instance.resolveMediaUrl(item.url);
                            return GestureDetector(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => item.isVideo
                                      ? InAppVideoPlayerScreen(url: url, title: item.originalName)
                                      : FullScreenImageScreen(url: url, title: item.originalName),
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: item.isVideo
                                    ? Container(
                                        color: const Color(0xFF111B21),
                                        child: const Center(
                                          child: CircleAvatar(
                                            radius: 20,
                                            backgroundColor: AppColors.emerald,
                                            child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
                                          ),
                                        ),
                                      )
                                    : Container(
                                        color: Colors.white,
                                        child: Image.network(
                                          url,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Center(
                                            child: Text(item.originalName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
                                          ),
                                        ),
                                      ),
                              ),
                            );
                          },
                        ),

                  // TAB 3: Clean WhatsApp Document Cards
                  files.isEmpty
                      ? _emptyVault(Icons.folder_open_rounded, 'لا توجد ملفات أو مستندات بعد')
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: files.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final f = files[i];
                            final url = ApiService.instance.resolveMediaUrl(f.url);
                            final ext = f.originalName.contains('.') ? f.originalName.split('.').last.toUpperCase() : 'FILE';
                            return Material(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              child: ListTile(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                leading: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: AppColors.emerald.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Center(
                                    child: Text(
                                      ext.length > 4 ? ext.substring(0, 4) : ext,
                                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: AppColors.emeraldDark),
                                    ),
                                  ),
                                ),
                                title: Text(f.originalName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                  '${(f.sizeBytes / 1024).toStringAsFixed(1)} KB • ${f.uploaderName}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                                trailing: const Icon(Icons.download_rounded, color: AppColors.emeraldDark),
                                onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                              ),
                            );
                          },
                        ),

                  // TAB 4: Clean Links Cards
                  links.isEmpty
                      ? _emptyVault(Icons.link_off_rounded, 'لا توجد روابط مشاركة في الشات بعد')
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: links.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final l = links[i];
                            final rawUrl = (l['url'] ?? '').toString();
                            final host = Uri.tryParse(rawUrl)?.host ?? rawUrl;
                            return Material(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              child: ListTile(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                leading: Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: AppColors.badgeBlue.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.link_rounded, color: AppColors.badgeBlue),
                                ),
                                title: Text(host, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                                subtitle: Text(
                                  rawUrl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: AppColors.badgeBlue, fontSize: 12),
                                ),
                                trailing: const Icon(Icons.open_in_new_rounded, size: 18, color: AppColors.textSecondary),
                                onTap: () => launchUrl(Uri.parse(rawUrl), mode: LaunchMode.externalApplication),
                              ),
                            );
                          },
                        ),
                ],
              ),
      ),
    );
  }

  Widget _actionButton(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 78,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: AppColors.surfaceGray,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppColors.emeraldDark, size: 22),
            const SizedBox(height: 5),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _roleBadge(RoomMember m) {
    Color bg;
    Color fg;
    switch (m.role) {
      case 'owner':
        bg = const Color(0xFFFEF3C7);
        fg = AppColors.badgeAmber;
        break;
      case 'admin':
        bg = const Color(0xFFD1FAE5);
        fg = AppColors.emeraldDark;
        break;
      case 'host':
        bg = const Color(0xFFE0F2FE);
        fg = AppColors.badgeBlue;
        break;
      case 'muse':
        bg = const Color(0xFFEDE9FE);
        fg = const Color(0xFF6D28D9);
        break;
      default:
        bg = AppColors.surfaceGray;
        fg = AppColors.textSecondary;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Text(m.roleLabelAr, style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );
  }

  Widget _emptyVault(IconData icon, String message) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 52, color: AppColors.textSecondary.withValues(alpha: 0.6)),
          const SizedBox(height: 10),
          Text(message, style: const TextStyle(color: AppColors.textSecondary, fontSize: 14)),
        ],
      ),
    );
  }
}
