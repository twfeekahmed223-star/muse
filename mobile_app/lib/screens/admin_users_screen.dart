import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/muse_avatar.dart';

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final _searchCtrl = TextEditingController();
  AdminStats? _stats;
  List<AdminUserRecord> _users = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ApiService.instance.fetchAdminOverview(q: _searchCtrl.text);
      if (mounted) {
        setState(() {
          _stats = res.stats;
          _users = res.users;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleRole(AdminUserRecord rec) async {
    final nextRole = rec.user.isAdmin ? 'user' : 'admin';
    try {
      await ApiService.instance.setAdminUserRole(rec.user.id, nextRole);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم تحديث صلاحية ${rec.user.displayName}')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  Future<void> _deleteUser(AdminUserRecord rec) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('تأكيد حذف المستخدم'),
        content: Text('هل تريد حذف حساب "${rec.user.displayName}" نهائياً من قاعدة البيانات؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.badgeRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ApiService.instance.deleteAdminUser(rec.user.id);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ApiService.instance.currentUser;
    final s = _stats;

    return Scaffold(
      backgroundColor: AppColors.surfaceGray,
      appBar: AppBar(
        title: const Text('قاعدة بيانات المستخدمين'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          if (s != null)
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      _statBox('المستخدمين', '${s.totalUsers}', Icons.people_outline, AppColors.emeraldDark),
                      const SizedBox(width: 8),
                      _statBox('الميوز', '${s.onlineMuses}/${s.totalMuses}', Icons.auto_awesome_outlined, AppColors.badgeBlue),
                      const SizedBox(width: 8),
                      _statBox('الجروبات', '${s.totalGroups}', Icons.groups_outlined, AppColors.badgeAmber),
                      const SizedBox(width: 8),
                      _statBox('الرسائل', '${s.totalMessages}', Icons.chat_bubble_outline, AppColors.textPrimary),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'قاعدة البيانات: ${s.databaseEngine}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),

          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                fillColor: Colors.white,
                hintText: 'بحث بالاسم أو الإيميل أو @username...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: _load),
              ),
              onSubmitted: (_) => _load(),
            ),
          ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text(_error!, style: const TextStyle(color: AppColors.badgeRed)))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                          itemCount: _users.length,
                          itemBuilder: (_, i) {
                            final rec = _users[i];
                            final u = rec.user;
                            final isSelf = u.id == me?.id;
                            return Card(
                              color: Colors.white,
                              margin: const EdgeInsets.only(bottom: 10),
                              child: ExpansionTile(
                                tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                leading: MuseAvatar(
                                  networkUrl: u.avatarUrl,
                                  fallbackLetter: u.displayName,
                                  radius: 22,
                                ),
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${u.displayName}${isSelf ? ' (أنت)' : ''}',
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                                      ),
                                    ),
                                    if (u.isAdmin)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Text('أدمن', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.badgeAmber)),
                                      ),
                                  ],
                                ),
                                subtitle: Text(
                                  '${u.email.isNotEmpty ? '${u.email} • ' : ''}@${u.username} • ${rec.museCount} ميوز',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Divider(),
                                        Text('طريقة الدخول: ${u.isGoogleUser ? 'Google' : 'كلمة مرور'}', style: const TextStyle(fontSize: 12.5)),
                                        if (rec.muses.isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: rec.muses
                                                .map((m) => Chip(
                                                      avatar: MuseAvatar(avatarKey: m['avatar_key'] ?? 'muse_01', radius: 11),
                                                      label: Text('${m['name']}'),
                                                    ))
                                                .toList(),
                                          ),
                                        ],
                                        if (!isSelf) ...[
                                          const SizedBox(height: 10),
                                          Row(
                                            children: [
                                              OutlinedButton.icon(
                                                onPressed: () => _toggleRole(rec),
                                                icon: Icon(u.isAdmin ? Icons.person_outline : Icons.admin_panel_settings_outlined, size: 16),
                                                label: Text(u.isAdmin ? 'إزالة الأدمن' : 'ترقية لأدمن'),
                                              ),
                                              const SizedBox(width: 8),
                                              TextButton.icon(
                                                onPressed: () => _deleteUser(rec),
                                                icon: const Icon(Icons.delete_outline, color: AppColors.badgeRed, size: 16),
                                                label: const Text('حذف', style: TextStyle(color: AppColors.badgeRed)),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _statBox(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: AppColors.surfaceGray,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
