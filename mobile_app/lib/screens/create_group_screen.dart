import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _joinCodeCtrl = TextEditingController();

  String _emoji = '🚀';
  final _emojis = ['🚀', '💼', '💻', '📈', '🎨', '🧠', '🔥', '📢'];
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
        avatarEmoji: _emoji,
        museIds: _selectedMuseIds.toList(),
      );
      if (!mounted) return;
      Navigator.pop(context, room);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _joinByLink() async {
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
      appBar: AppBar(title: const Text('👥 جروب عمل جديد أو انضمام')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('إنشاء جروب عمل جديد', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: _emojis.map((e) {
                      return ChoiceChip(
                        label: Text(e, style: const TextStyle(fontSize: 18)),
                        selected: e == _emoji,
                        onSelected: (_) => setState(() => _emoji = e),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم الجروب (مثل: جروب شغل البرمجة / جروب التسويق)',
                      prefixIcon: Icon(Icons.groups_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'وصف الجروب (اختياري)',
                      prefixIcon: Icon(Icons.notes_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_myMuses.isNotEmpty) ...[
                    const Text('إضافة الميوز بتوعك للجروب (أو ابعتلهم اللينك لاحقاً):',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5)),
                    const SizedBox(height: 8),
                    ..._myMuses.map((m) => CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _selectedMuseIds.contains(m.id),
                          title: Text('${m.avatarEmoji} ${m.name}'),
                          subtitle: Text(m.isOnline ? 'متصل الآن 🟢' : 'في انتظار الربط 🟡', style: const TextStyle(fontSize: 12)),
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
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _loading ? null : _createGroup,
                      icon: const Icon(Icons.add_circle_outline),
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                      label: const Text('إنشاء الجروب وتوليد لينك الدعوة 🚀'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('الانضمام لجروب برابط أو كود دعوة', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  const Text(
                    'لو شخص تاني على التطبيق بعتلك لينك جروب، الصقه هنا وانضم بضغطة، وتقدر بعدها تضم الميوز بتوعك كمان!',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _joinCodeCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'رابط الجروب أو كود الانضمام',
                      hintText: 'https://.../join/AB12CD34 أو AB12CD34',
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _loading ? null : _joinByLink,
                      icon: const Icon(Icons.login_rounded),
                      label: const Text('انضمام للجروب'),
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
