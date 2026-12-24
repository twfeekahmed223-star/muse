import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme.dart';
import '../widgets/muse_avatar.dart';

class ConnectMuseScreen extends StatefulWidget {
  const ConnectMuseScreen({super.key});

  @override
  State<ConnectMuseScreen> createState() => _ConnectMuseScreenState();
}

class _ConnectMuseScreenState extends State<ConnectMuseScreen> {
  final _nameCtrl = TextEditingController();
  final _roleCtrl = TextEditingController();
  String _selectedAvatar = 'muse_01';

  bool _loading = false;
  String? _createdMuseId;
  String? _dmRoomId;
  String? _pairingPrompt;
  String? _secretToken;
  bool _isConnectedOnline = false;
  bool _simulating = false;

  StreamSubscription? _statusSub;

  @override
  void initState() {
    super.initState();
    _statusSub = SocketService.instance.onMuseStatusChanged.listen((ev) {
      if (ev['muse_id'] == _createdMuseId && ev['status'] == 'online') {
        if (mounted) {
          setState(() => _isConnectedOnline = true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('تم ربط ميوز "${_nameCtrl.text}" وهو متصل الآن'),
              backgroundColor: AppColors.emeraldDark,
            ),
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _nameCtrl.dispose();
    _roleCtrl.dispose();
    super.dispose();
  }

  Future<void> _createMuse() async {
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اكتب اسم للميوز أولاً')),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await ApiService.instance.createMuse(
        name: _nameCtrl.text.trim(),
        rolePrompt: _roleCtrl.text.trim(),
        avatarKey: _selectedAvatar,
      );
      setState(() {
        _createdMuseId = res['muse']['id'];
        _dmRoomId = res['dm_room']['id'];
        _pairingPrompt = res['pairing_prompt'];
        _secretToken = res['secret_token'];
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copyPrompt() async {
    if (_pairingPrompt == null) return;
    await Clipboard.setData(ClipboardData(text: _pairingPrompt!));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم نسخ برومبت الربط — أرسله لميوز الآن ليفتح لك النافذة الآمنة'),
        backgroundColor: AppColors.emeraldDark,
      ),
    );
  }

  Future<void> _copySecretToken() async {
    if (_secretToken == null) return;
    await Clipboard.setData(ClipboardData(text: _secretToken!));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم نسخ التوكن السري — الصقه في نافذة بيانات الاعتماد الآمنة داخل ميوز'),
        backgroundColor: AppColors.emeraldDark,
      ),
    );
  }

  Future<void> _startSimulator() async {
    if (_createdMuseId == null) return;
    setState(() => _simulating = true);
    try {
      await ApiService.instance.toggleMuseSimulator(_createdMuseId!, true);
      setState(() => _isConnectedOnline = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _simulating = false);
    }
  }

  String _maskToken(String token) {
    if (token.length <= 10) return '••••••••';
    return '${token.substring(0, 6)}••••••••••••••••${token.substring(token.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ربط ميوز جديد')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_pairingPrompt == null) ...[
            Center(
              child: MuseAvatar(avatarKey: _selectedAvatar, radius: 42),
            ),
            const SizedBox(height: 12),
            const Text(
              'اختر صورة أفاتار لميوز (24 شكل)',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceGray,
                borderRadius: BorderRadius.circular(16),
              ),
              child: MuseAvatarPicker(
                selectedKey: _selectedAvatar,
                onSelected: (k) => setState(() => _selectedAvatar = k),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'اسم الميوز (مثل: ميوز البرمجة، ميوز التسويق)',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _roleCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'التخصص / الدور (اختياري)',
                hintText: 'مثلاً: مسؤول كتابة الكود ومراجعة المشاريع',
                prefixIcon: Icon(Icons.work_outline_rounded),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _loading ? null : _createMuse,
              icon: const Icon(Icons.link_rounded),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
              label: _loading
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('تجهيز برومبت الربط والتوكن الآمن'),
            ),
          ] else ...[
            // Live Connection Status Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _isConnectedOnline ? const Color(0xFFECFDF5) : AppColors.surfaceGray,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _isConnectedOnline ? AppColors.emerald : AppColors.border,
                ),
              ),
              child: Row(
                children: [
                  MuseAvatar(avatarKey: _selectedAvatar, radius: 24, showOnlineDot: _isConnectedOnline),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isConnectedOnline ? 'متصل الآن — تم الربط بنجاح' : 'في انتظار ربط "${_nameCtrl.text}"...',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14.5,
                            color: _isConnectedOnline ? AppColors.emeraldDark : AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _isConnectedOnline
                              ? 'يمكنك فتح المحادثة أو دعوته لأي جروب الآن'
                              : 'نفّذ الخطوتين بالأسفل ليظهر متصل تلقائياً',
                          style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // STEP 1: Copy Full Pairing Prompt (NO raw token inside!)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        CircleAvatar(radius: 13, backgroundColor: AppColors.emerald, child: Text('1', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
                        SizedBox(width: 8),
                        Text('انسخ برومبت الربط وأرسله لميوز', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'البرومبت يعطي ميوز الإذن الكامل والمستمر بدون نوافذ متكررة، ويطلب منه فتح النافذة الآمنة مرة واحدة لإدخال التوكن.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _copyPrompt,
                        icon: const Icon(Icons.copy_all_rounded),
                        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)),
                        label: const Text('نسخ برومبت الربط بالكامل'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // STEP 2: Dedicated Masked Secret Token Copy Card for Secure Credential Prompt!
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        CircleAvatar(radius: 13, backgroundColor: AppColors.emeraldDark, child: Text('2', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
                        SizedBox(width: 8),
                        Text('التوكن السري (للنافذة الآمنة فقط)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'أول ما ميوز يفتحلك نافذة بيانات الاعتماد الآمنة، انسخ التوكن من هنا والصقه فيها مباشرة.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.vpn_key_outlined, size: 18, color: AppColors.emeraldDark),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _maskToken(_secretToken ?? ''),
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(fontFamily: 'monospace', fontSize: 13, color: AppColors.textPrimary),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _copySecretToken,
                        icon: const Icon(Icons.key_rounded, size: 18),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
                        label: const Text('نسخ التوكن السري'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Optional simulator test button
            if (!_isConnectedOnline)
              TextButton.icon(
                onPressed: _simulating ? null : _startSimulator,
                icon: const Icon(Icons.bolt_rounded, color: AppColors.textSecondary),
                label: const Text('أو تشغيل محاكي تجريبي سريع للاختبار', style: TextStyle(color: AppColors.textSecondary)),
              ),

            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, _dmRoomId),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.emeraldDark,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              label: const Text('فتح المحادثة الآن'),
            ),
          ],
        ],
      ),
    );
  }
}
