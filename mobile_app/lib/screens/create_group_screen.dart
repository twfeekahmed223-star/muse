import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/muse_avatar.dart';

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _joinCodeCtrl = TextEditingController();

  String _selectedAvatar = 'muse_05';
  List<MuseAgent> _myMuses = [];
  final Set<String> _selectedMuseIds = {};
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadMuses();
  }

  Future<void> _loadMuses() async {
    try {
      final list = await ApiService.instance.fetchMuses();
      if (mounted) setState(() => _myMuses = list);
    } catch (_) {}
  }

  Future<void> _createGroup() async {
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اكتب اسم الجروب أولاً')));
      return;
    }
    setState(() => _loading = true);
    try {
      final room = await ApiService.instance.createGroup(
        name: _nameCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        avatarKey: _selectedAvatar,
        museIds: _selectedMuseIds.toList(),
      );
      if (!mounted) return;
      Navigator.pop(context, room);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _joinByCode() async {
    if (_joinCodeCtrl.text.trim().isEmpty) return;
    setState(() => _loading = true);
    try {
      final room = await ApiService.instance.joinGroupByCode(_joinCodeCtrl.text.trim());
      if (!mounted) return;
      Navigator.pop(context, room);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('جروب جديد أو انضمام')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(child: MuseAvatar(avatarKey: _selectedAvatar, radius: 38)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceGray,
              borderRadius: BorderRadius.circular(14),
            ),
            child: MuseAvatarPicker(
              selectedKey: _selectedAvatar,
              onSelected: (k) => setState(() => _selectedAvatar = k),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'اسم الجروب (مثل: جروب الشغل / فريق البرمجة)',
              prefixIcon: Icon(Icons.groups_outlined),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _descCtrl,
            decoration: const InputDecoration(
              labelText: 'وصف الجروب (اختياري)',
              prefixIcon: Icon(Icons.notes_rounded),
            ),
          ),
          if (_myMuses.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('اختر الميوز للانضمام للجروب:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            const SizedBox(height: 6),
            ..._myMuses.map((m) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _selectedMuseIds.contains(m.id),
                  secondary: MuseAvatar(avatarKey: m.avatarKey, radius: 18, showOnlineDot: m.isOnline),
                  title: Text(m.name),
                  subtitle: Text(m.isOnline ? 'متصل الآن' : 'في انتظار الربط', style: const TextStyle(fontSize: 12)),
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        _selectedMuseIds.add(m.id);
                      } else {
                        _selectedMuseIds.remove(m.id);
                      }
                    });
                  },
                )),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _loading ? null : _createGroup,
            icon: const Icon(Icons.add_circle_outline),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
            label: const Text('إنشاء الجروب'),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Divider(),
          ),
          const Text('الانضمام لجروب بكود أو رابط دعوة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 10),
          TextField(
            controller: _joinCodeCtrl,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'كود الدعوة أو الرابط',
              hintText: 'MUSE-AB12CD',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _loading ? null : _joinByCode,
            icon: const Icon(Icons.login_rounded),
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)),
            label: const Text('انضمام'),
          ),
        ],
      ),
    );
  }
}
