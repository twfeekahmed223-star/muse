import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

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
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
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
        SnackBar(content: Text('تم تحديث صلاحية ${rec.user.displayName} إلى ${nextRole == 'admin' ? 'أدمن 👑' : 'مستخدم'}')),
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
        backgroundColor: AppColors.appBar,
        title: const Text('تأكيد حذف المستخدم'),
        content: Text('هل تريد حذف حساب "${rec.user.displayName}" وجميع الميوز المرتبطة به من قاعدة البيانات؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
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
      appBar: AppBar(
        title: const Text('👥 قاعدة بيانات المستخدمين'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          if (s != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: Column(
                children: [
                  Row(
                    children: [
                      _statBox('المستخدمين', '${s.totalUsers}', Icons.people_rounded, AppColors.emerald),
                      const SizedBox(width: 8),
                      _statBox('الميوز', '${s.onlineMuses}/${s.totalMuses}', Icons.auto_awesome, AppColors.museViolet),
                      const SizedBox(width: 8),
                      _statBox('الجروبات', '${s.totalGroups}', Icons.groups_rounded, AppColors.usBlue),
                      const SizedBox(width: 8),
                      _statBox('الرسائل', '${s.totalMessages}', Icons.chat_rounded, AppColors.warning),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      '🗄️ محرك قاعدة البيانات: ${s.databaseEngine}',
                      style: const TextStyle(fontSize: 12, color: AppColors.usBlue),
                    ),
                  ),
                ],
              ),
            ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'ابحث بالاسم أو الإيميل أو @username...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded),
                  onPressed: _load,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
              onSubmitted: (_) => _load(),
            ),
          ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!, style: const TextStyle(color: Colors.redAccent))))
                    : _users.isEmpty
                        ? const Center(child: Text('لا يوجد مستخدمين مطابقين', style: TextStyle(color: AppColors.textSecondary)))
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
                                  margin: const EdgeInsets.only(bottom: 10),
                                  child: ExpansionTile(
                                    tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                    leading: CircleAvatar(
                                      backgroundColor: u.isAdmin ? AppColors.warning : AppColors.emerald,
                                      backgroundImage: u.avatarUrl.isNotEmpty ? NetworkImage(u.avatarUrl) : null,
                                      child: u.avatarUrl.isEmpty
                                          ? Text(u.displayName.characters.first.toUpperCase(),
                                              style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold))
                                          : null,
                                    ),
                                    title: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${u.displayName}${isSelf ? ' (أنت)' : ''}',
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                                          ),
                                        ),
                                        if (u.isAdmin)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppColors.warning.withValues(alpha: 0.2),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: const Text('👑 أدمن', style: TextStyle(fontSize: 10.5, color: AppColors.warning)),
                                          ),
                                      ],
                                    ),
                                    subtitle: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          u.email.isNotEmpty ? '${u.email} • @${u.username}' : '@${u.username}',
                                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                        ),
                                        const SizedBox(height: 3),
                                        Wrap(
                                          spacing: 8,
                                          children: [
                                            Text(
                                              u.isGoogleUser ? '🔵 Google' : '🔑 Password',
                                              style: const TextStyle(fontSize: 11.5, color: AppColors.usBlue),
                                            ),
                                            Text('✨ ${rec.museCount} ميوز', style: const TextStyle(fontSize: 11.5)),
                                            Text('👥 ${rec.groupCount} جروب', style: const TextStyle(fontSize: 11.5)),
                                          ],
                                        ),
                                      ],
                                    ),
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            const Divider(),
                                            Text('المعرف (ID): ${u.id}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                            if (u.createdAt.isNotEmpty)
                                              Text('تاريخ التسجيل: ${u.createdAt.split('.').first.replaceFirst('T', ' ')}',
                                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                            if (rec.muses.isNotEmpty) ...[
                                              const SizedBox(height: 8),
                                              const Text('الميوز المرتبطة بهذا الحساب:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                              const SizedBox(height: 4),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 6,
                                                children: rec.muses
                                                    .map((m) => Chip(
                                                          visualDensity: VisualDensity.compact,
                                                          label: Text(
                                                            '${m['avatar_emoji'] ?? '✨'} ${m['name']} (${m['status'] == 'online' ? '🟢' : '⚪'})',
                                                            style: const TextStyle(fontSize: 11.5),
                                                          ),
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
                                                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 16),
                                                    label: const Text('حذف', style: TextStyle(color: Colors.redAccent)),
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
          color: AppColors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            Text(label, style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
