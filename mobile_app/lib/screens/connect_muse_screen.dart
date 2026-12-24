import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme.dart';

class ConnectMuseScreen extends StatefulWidget {
  const ConnectMuseScreen({super.key});

  @override
  State<ConnectMuseScreen> createState() => _ConnectMuseScreenState();
}

class _ConnectMuseScreenState extends State<ConnectMuseScreen> {
  final _nameCtrl = TextEditingController();
  final _roleCtrl = TextEditingController();
  String _selectedEmoji = '✨';
  final _emojis = ['✨', '🤖', '🧠', '💼', '💻', '🎨', '📊', '⚡', '🛡️'];

  bool _loading = false;
  String? _createdMuseId;
  String? _dmRoomId;
  String? _pairingPrompt;
  String? _openapiUrl;
  String? _mcpUrl;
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
            SnackBar(content: Text('🎉 تم ربط ميوز "${_nameCtrl.text}" بنجاح وهو متصل الآن!')),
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
        const SnackBar(content: Text('اكتب اسم للميوز أولاً (مثلاً: ميوز الشغل)')),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await ApiService.instance.createMuse(
        name: _nameCtrl.text.trim(),
        rolePrompt: _roleCtrl.text.trim(),
        avatarEmoji: _selectedEmoji,
      );
      setState(() {
        _createdMuseId = res['muse']['id'];
        _dmRoomId = res['dm_room']['id'];
        _pairingPrompt = res['pairing_prompt'];
        _openapiUrl = res['openapi_url'];
        _mcpUrl = res['mcp_url'];
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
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
        content: Text('✅ تم نسخ برومبت الربط! ابعته لميوز دلوقتي وهيظهر متصل هنا فوراً'),
        backgroundColor: AppColors.emerald,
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('✨ ربط ميوز جديد')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_pairingPrompt == null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('بيانات الميوز الجديد', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    const Text(
                      'هيتم إنشاء غرفة خاصة زي الواتساب للميوز ده + توليد برومبت ربط جاهز للنسخ في ضغطة واحدة.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      children: _emojis.map((e) {
                        final selected = e == _selectedEmoji;
                        return ChoiceChip(
                          label: Text(e, style: const TextStyle(fontSize: 18)),
                          selected: selected,
                          onSelected: (_) => setState(() => _selectedEmoji = e),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم الميوز (مثل: ميوز البرمجة، ميوز التسويق)',
                        prefixIcon: Icon(Icons.auto_awesome),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _roleCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'تخصص / دور الميوز (اختياري)',
                        hintText: 'مثلاً: مسؤول كتابة الكود ومراجعة المشاريع في الجروب',
                        prefixIcon: Icon(Icons.psychology_alt_outlined),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _loading ? null : _createMuse,
                        icon: const Icon(Icons.link_rounded),
                        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
                        label: _loading
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('إنشاء وتوليد برومبت الربط 🔗'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            // Live connection banner
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _isConnectedOnline
                    ? AppColors.emerald.withValues(alpha: 0.16)
                    : AppColors.museViolet.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _isConnectedOnline ? AppColors.emerald : AppColors.museViolet,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _isConnectedOnline ? Icons.check_circle_rounded : Icons.radar_rounded,
                    color: _isConnectedOnline ? AppColors.emerald : AppColors.museViolet,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isConnectedOnline
                              ? 'متصل الآن! تم الربط بنجاح ✅'
                              : 'في انتظار اتصال ميوز "${_nameCtrl.text}"...',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                        ),
                        Text(
                          _isConnectedOnline
                              ? 'تقدر تفتح الشات بتاعه دلوقتي أو تبعتله لينك أي جروب ينضم له!'
                              : 'انسخ البرومبت بالأسفل وابعته لميوز — بمجرد ما يربط هيظهر هنا فوراً',
                          style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Big 1-Tap Copy Button
            FilledButton.icon(
              onPressed: _copyPrompt,
              icon: const Icon(Icons.copy_all_rounded),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                backgroundColor: AppColors.emerald,
              ),
              label: const Text('ربط — نسخ برومبت الربط لميوز 📋', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 10),

            // Simulator quick test button
            OutlinedButton.icon(
              onPressed: _simulating || _isConnectedOnline ? null : _startSimulator,
              icon: const Icon(Icons.bolt_rounded, color: AppColors.warning),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
                side: const BorderSide(color: AppColors.warning),
              ),
              label: Text(
                _isConnectedOnline
                    ? 'ميوز متصل وجاهز للشات ✅'
                    : 'تشغيل محاكي ميوز للتجربة الفورية الآن ⚡',
                style: const TextStyle(color: AppColors.warning),
              ),
            ),
            const SizedBox(height: 14),

            // Endpoints quick reference for Meta Muse Custom Connector / MCP
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('روابط Meta Muse Custom Connector & MCP:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 6),
                    SelectableText('OpenAPI: $_openapiUrl', style: const TextStyle(color: AppColors.usBlue, fontSize: 12)),
                    SelectableText('MCP URL: $_mcpUrl', style: const TextStyle(color: AppColors.usBlue, fontSize: 12)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Prompt preview box
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('نص برومبت الربط:', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    SelectableText(
                      _pairingPrompt!,
                      style: const TextStyle(fontSize: 12, height: 1.5, color: Color(0xFFCBD5E1)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(context, _dmRoomId),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.museViolet,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text('فتح غرفة الشات الآن 💬'),
            ),
          ],
        ],
      ),
    );
  }
}
