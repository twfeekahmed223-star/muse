import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/muse_avatar.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<PendingInvite> _invites = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await ApiService.instance.fetchPendingInvites();
      if (mounted) setState(() => _invites = list);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _respond(PendingInvite inv, bool accept) async {
    try {
      await ApiService.instance.respondToInvite(inv.id, accept);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(accept ? 'تم قبول الدعوة والانضمام إلى "${inv.roomName}"' : 'تم رفض الدعوة'),
          backgroundColor: accept ? AppColors.emeraldDark : AppColors.textSecondary,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإشعارات وطلبات الدعوة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _invites.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.notifications_none_rounded, size: 54, color: AppColors.textSecondary),
                      SizedBox(height: 10),
                      Text('لا توجد طلبات دعوة جديدة حالياً', style: TextStyle(color: AppColors.textSecondary, fontSize: 15)),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: _invites.length,
                    itemBuilder: (_, i) {
                      final inv = _invites[i];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  MuseAvatar(avatarKey: inv.roomAvatarKey, radius: 24),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'دعوة للانضمام إلى "${inv.roomName}"',
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'بواسطة ${inv.invitedByName}',
                                          style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (inv.roomDescription.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(inv.roomDescription, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                              ],
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: () => _respond(inv, true),
                                      icon: const Icon(Icons.check_rounded, size: 18),
                                      label: const Text('قبول الانضمام'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () => _respond(inv, false),
                                      icon: const Icon(Icons.close_rounded, size: 18),
                                      label: const Text('رفض'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
