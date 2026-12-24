import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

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

  Future<void> _copyInviteLink() async {
    final url = _vault?['room']?['invite_url'] ?? '';
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم نسخ رابط الجروب! ابعته لميوز أو لشخص تاني على التطبيق 📋')),
    );
  }

  Future<void> _addHumanDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppColors.appBar,
        title: const Text('إضافة شخص للجروب'),
        content: TextField(
          controller: ctrl,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(
            labelText: 'اسم المستخدم (username)',
            hintText: 'مثلاً: ali',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إضافة')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      try {
        await ApiService.instance.inviteMemberToRoom(
          widget.roomId,
          memberType: 'user',
          username: ctrl.text.trim(),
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

  Future<void> _addMyMuseDialog() async {
    final existingIds = (_vault?['members'] as List? ?? [])
        .where((m) => m['type'] == 'muse')
        .map((m) => m['id'].toString())
        .toSet();
    final available = _myMuses.where((m) => !existingIds.contains(m.id)).toList();

    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('كل الميوز بتوعك موجودين بالفعل في هذا الجروب!')),
      );
      return;
    }

    final picked = await showModalBottomSheet<MuseAgent>(
      context: context,
      backgroundColor: AppColors.appBar,
      builder: (_) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          const Text('اختر ميوز لإضافته للجروب', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 10),
          ...available.map((m) => ListTile(
                leading: Text(m.avatarEmoji, style: const TextStyle(fontSize: 22)),
                title: Text(m.name),
                subtitle: Text(m.isOnline ? 'متصل الآن 🟢' : 'في انتظار الربط 🟡'),
                onTap: () => Navigator.pop(context, m),
              )),
        ],
      ),
    );

    if (picked != null) {
      await ApiService.instance.inviteMemberToRoom(
        widget.roomId,
        memberType: 'muse',
        memberId: picked.id,
      );
      await _load();
    }
  }

  Future<void> _addLinkedAccountDialog() async {
    String provider = 'Meta Muse';
    final labelCtrl = TextEditingController();
    final handleCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: AppColors.appBar,
          title: const Text('ربط حساب خارجي بالغرفة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: provider,
                items: const [
                  DropdownMenuItem(value: 'Meta Muse', child: Text('Meta Muse')),
                  DropdownMenuItem(value: 'WhatsApp', child: Text('WhatsApp')),
                  DropdownMenuItem(value: 'GitHub', child: Text('GitHub')),
                  DropdownMenuItem(value: 'Notion', child: Text('Notion')),
                  DropdownMenuItem(value: 'Google Drive', child: Text('Google Drive')),
                  DropdownMenuItem(value: 'Telegram', child: Text('Telegram')),
                ],
                onChanged: (v) => setS(() => provider = v ?? 'Meta Muse'),
              ),
              const SizedBox(height: 10),
              TextField(controller: labelCtrl, decoration: const InputDecoration(labelText: 'اسم الحساب')),
              const SizedBox(height: 10),
              TextField(
                controller: handleCtrl,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'المعرف / الرابط / الإيميل'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );

    if (ok == true && handleCtrl.text.trim().isNotEmpty) {
      await ApiService.instance.addLinkedAccount(
        provider: provider,
        label: labelCtrl.text.trim().isEmpty ? provider : labelCtrl.text.trim(),
        handle: handleCtrl.text.trim(),
        roomId: widget.roomId,
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = _vault?['room'] as Map<String, dynamic>?;
    final isGroup = room?['type'] == 'group';
    final members = (_vault?['members'] as List? ?? []).map((e) => RoomMember.fromJson(e)).toList();
    final media = (_vault?['media'] as List? ?? []).map((e) => MediaAttachment.fromJson(e)).toList();
    final files = (_vault?['files'] as List? ?? []).map((e) => MediaAttachment.fromJson(e)).toList();
    final links = (_vault?['links'] as List? ?? []).cast<Map<String, dynamic>>();
    final linkedAccounts = (_vault?['linked_accounts'] as List? ?? []).cast<Map<String, dynamic>>();
    final delegations = (_vault?['delegations'] as List? ?? []).cast<Map<String, dynamic>>();

    final me = ApiService.instance.currentUser;
    final myOwnedMusesInRoom = members.where((m) => m.isMuse && m.ownerId == me?.id).toList();

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(room?['name'] ?? widget.roomName),
          actions: [
            if (isGroup)
              IconButton(
                tooltip: 'نسخ رابط الدعوة',
                onPressed: _copyInviteLink,
                icon: const Icon(Icons.link_rounded),
              ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'الأعضاء والصلاحيات'),
              Tab(text: 'الوسائط والصور'),
              Tab(text: 'الملفات'),
              Tab(text: 'الروابط والحسابات'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  // TAB 1: Members, Invite Link & Owner Delegation Controls
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (isGroup)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('رابط دعوة الجروب (للأشخاص والميوز)', style: TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 6),
                                SelectableText(
                                  room?['invite_url'] ?? '',
                                  style: const TextStyle(color: AppColors.usBlue, fontSize: 12.5),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: _copyInviteLink,
                                      icon: const Icon(Icons.copy, size: 16),
                                      label: const Text('نسخ الرابط'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _addMyMuseDialog,
                                      icon: const Icon(Icons.auto_awesome, size: 16),
                                      label: const Text('إضافة ميوز'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _addHumanDialog,
                                      icon: const Icon(Icons.person_add_alt, size: 16),
                                      label: const Text('إضافة شخص'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Text('الأعضاء والميوز (${members.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 8),
                      ...members.map((m) {
                        final isOtherHumanOrOtherMuse =
                            (m.type == 'user' && m.id != me?.id) || (m.isMuse && m.ownerId != me?.id);
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      backgroundColor: m.isMuse ? AppColors.museViolet : AppColors.emerald,
                                      child: Text(m.isMuse ? m.avatarEmoji : m.name.characters.first.toUpperCase()),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${m.name} ${m.id == me?.id ? '(أنت 👑)' : ''}',
                                            style: const TextStyle(fontWeight: FontWeight.bold),
                                          ),
                                          Text(
                                            m.isMuse
                                                ? '✨ ميوز • المالك: ${m.ownerName ?? ''} • ${m.isOnline ? 'متصل 🟢' : 'غير متصل ⚪'}'
                                                : '@${m.handle} • عضو',
                                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                // Owner Delegation toggle: let my Muse obey this other person/Muse!
                                if (isOtherHumanOrOtherMuse && myOwnedMusesInRoom.isNotEmpty) ...[
                                  const Divider(height: 16),
                                  ...myOwnedMusesInRoom.map((ownedMuse) {
                                    final isAllowed = delegations.any((d) =>
                                        d['muse_id'] == ownedMuse.id &&
                                        d['delegate_type'] == m.type &&
                                        d['delegate_id'] == m.id &&
                                        (d['can_command'] == 1 || d['can_command'] == true));
                                    return SwitchListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(
                                        'اسمح لـ "${ownedMuse.name}" يسمع كلام ${m.name}',
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                      value: isAllowed,
                                      onChanged: (val) async {
                                        await ApiService.instance.setDelegation(
                                          roomId: widget.roomId,
                                          museId: ownedMuse.id,
                                          delegateType: m.type,
                                          delegateId: m.id,
                                          canCommand: val,
                                        );
                                        await _load();
                                      },
                                    );
                                  }),
                                ],
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ),

                  // TAB 2: Media Grid Vault (Images / Videos)
                  media.isEmpty
                      ? const Center(child: Text('لا توجد صور أو وسائط في هذا المستودع بعد 🖼️', style: TextStyle(color: AppColors.textSecondary)))
                      : GridView.builder(
                          padding: const EdgeInsets.all(10),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                          itemCount: media.length,
                          itemBuilder: (_, i) {
                            final item = media[i];
                            final url = ApiService.instance.resolveMediaUrl(item.url);
                            return InkWell(
                              onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.network(
                                  url,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    color: AppColors.card,
                                    child: Center(child: Text(item.originalName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11))),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),

                  // TAB 3: Files Vault (PDFs, Docs, Audio)
                  files.isEmpty
                      ? const Center(child: Text('لا توجد ملفات أو مستندات مرفوعة بعد 📁', style: TextStyle(color: AppColors.textSecondary)))
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: files.length,
                          itemBuilder: (_, i) {
                            final f = files[i];
                            final url = ApiService.instance.resolveMediaUrl(f.url);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: const Icon(Icons.description_rounded, color: AppColors.emerald),
                                title: Text(f.originalName, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text('${(f.sizeBytes / 1024).toStringAsFixed(1)} KB • بواسطة ${f.uploaderName}'),
                                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                                onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                              ),
                            );
                          },
                        ),

                  // TAB 4: Links & Connected/Linked Accounts
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('🔗 الحسابات المرتبطة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          TextButton.icon(
                            onPressed: _addLinkedAccountDialog,
                            icon: const Icon(Icons.add),
                            label: const Text('ربط حساب'),
                          ),
                        ],
                      ),
                      if (linkedAccounts.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text('اربط حساباتك (Meta Muse, GitHub, Notion, Drive) لتظهر هنا', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                        )
                      else
                        ...linkedAccounts.map((a) => Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: const CircleAvatar(
                                  backgroundColor: AppColors.appBar,
                                  child: Icon(Icons.hub_rounded, color: AppColors.usBlue, size: 20),
                                ),
                                title: Text('${a['provider']} — ${a['account_label']}'),
                                subtitle: Text('${a['account_handle']} • ${a['owner_name'] ?? ''}'),
                                trailing: a['user_id'] == me?.id
                                    ? IconButton(
                                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                        onPressed: () async {
                                          await ApiService.instance.deleteLinkedAccount(a['id']);
                                          await _load();
                                        },
                                      )
                                    : null,
                              ),
                            )),
                      const Divider(height: 28),
                      Text('🌐 الروابط المشتركة في الشات (${links.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 8),
                      if (links.isEmpty)
                        const Text('لا توجد روابط في الشات بعد', style: TextStyle(color: AppColors.textSecondary, fontSize: 13))
                      else
                        ...links.map((l) => Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: const Icon(Icons.link_rounded, color: AppColors.usBlue),
                                title: Text(l['url'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.usBlue, fontSize: 13)),
                                subtitle: Text('بواسطة ${l['sender_name'] ?? ''}'),
                                onTap: () => launchUrl(Uri.parse(l['url']), mode: LaunchMode.externalApplication),
                              ),
                            )),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
