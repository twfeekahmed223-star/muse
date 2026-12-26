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
  final _apiKeyCtrl = TextEditingController();
  final _webhookCtrl = TextEditingController();
  String _selectedAvatar = 'muse_01';
  bool _showInstantApiKey = false;

  bool _loading = false;
  String? _createdMuseId;
  String? _dmRoomId;
  String? _pairingPrompt;
  String? _secretToken;
  String? _mcpConnectorUrl;
  bool _isConnectedOnline = false;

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
              content: Text('تم ربط "${_nameCtrl.text}" وهو متصل الآن'),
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
    _apiKeyCtrl.dispose();
    _webhookCtrl.dispose();
    super.dispose();
  }

  Future<void> _createAi() async {
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اكتب اسم الـ AI أولاً')),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final hasDirectPush = _apiKeyCtrl.text.trim().isNotEmpty || _webhookCtrl.text.trim().isNotEmpty;
      final res = await ApiService.instance.createMuse(
        name: _nameCtrl.text.trim(),
        rolePrompt: '',
        avatarKey: _selectedAvatar,
        aiApiKey: _apiKeyCtrl.text.trim(),
        webhookUrl: _webhookCtrl.text.trim(),
      );
      if (hasDirectPush && mounted) {
        Navigator.pop(context, res['dm_room']['id']?.toString());
        return;
      }
      setState(() {
        _createdMuseId = res['muse']['id'];
        _dmRoomId = res['dm_room']['id'];
        _pairingPrompt = res['pairing_prompt'];
        _secretToken = res['secret_token'];
        _mcpConnectorUrl = res['mcp_connector_url'];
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
        content: Text('تم نسخ برومبت الربط — أرسله لأنتجرافيتي أو ميوز أو أي AI الآن'),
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
        content: Text('تم نسخ التوكن السري للنافذة الآمنة'),
        backgroundColor: AppColors.emeraldDark,
      ),
    );
  }

  Future<void> _copyMcpUrl() async {
    if (_mcpConnectorUrl == null) return;
    await Clipboard.setData(ClipboardData(text: _mcpConnectorUrl!));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم نسخ رابط MCP الجاهز — الصقه في Claude (Add custom connector) أو Antigravity'),
        backgroundColor: AppColors.emeraldDark,
      ),
    );
  }

  String _maskToken(String token) {
    if (token.length <= 10) return '••••••••';
    return '${token.substring(0, 6)}••••••••••••••••${token.substring(token.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إضافة AI جديد')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_pairingPrompt == null) ...[
            Center(child: MuseAvatar(avatarKey: _selectedAvatar, radius: 42)),
            const SizedBox(height: 10),
            const Text(
              'اختر صورة أفاتار',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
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
            const SizedBox(height: 18),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'اسم الـ AI (مثل: أنتجرافيتي، ميوز، جيميناي...)',
                prefixIcon: Icon(Icons.smart_toy_outlined),
              ),
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: () => setState(() => _showInstantApiKey = !_showInstantApiKey),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    Icon(
                      _showInstantApiKey ? Icons.keyboard_arrow_up : Icons.bolt_rounded,
                      size: 19,
                      color: AppColors.emeraldDark,
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'الربط الفوري المباشر: Webhook أو API Key (رد خلال 2-5 ثواني)',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.emeraldDark),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showInstantApiKey) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _webhookCtrl,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'Webhook URL (السيرفر يبعتله تنبيه فوري فور أي نشاط)',
                  hintText: 'https://your-webhook-url.com/muse',
                  prefixIcon: Icon(Icons.webhook_rounded),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _apiKeyCtrl,
                textDirection: TextDirection.ltr,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'أو API Key مباشر (Gemini / OpenAI / Claude / OpenRouter)',
                  hintText: 'AIza... أو sk-...',
                  prefixIcon: Icon(Icons.key_outlined),
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'السيرفر يدفع الرسالة فوراً للـ Webhook أو الـ API في نفس اللحظة بدون أي تأخير.',
                style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _loading ? null : _createAi,
              icon: const Icon(Icons.add_link_rounded),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
              label: _loading
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text((_apiKeyCtrl.text.trim().isNotEmpty || _webhookCtrl.text.trim().isNotEmpty)
                      ? 'إضافة وتشغيل فوري'
                      : 'إنشاء وتجهيز برومبت الربط'),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _isConnectedOnline ? const Color(0xFFECFDF5) : AppColors.surfaceGray,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _isConnectedOnline ? AppColors.emerald : AppColors.border),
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
                          _isConnectedOnline ? 'متصل الآن — جاهز للشات' : 'في انتظار اتصال "${_nameCtrl.text}"...',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14.5,
                            color: _isConnectedOnline ? AppColors.emeraldDark : AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'يدعم أنتجرافيتي، ميوز، أو أي وكيل AI عبر MCP / Stream',
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('1) برومبت الربط الفوري', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                    const SizedBox(height: 6),
                    const Text(
                      'أرسله لأنتجرافيتي أو ميوز ليفتح الاتصال الحي الفوري (بدون فحص كل دقيقة).',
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
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('2) التوكن السري (للنافذة الآمنة)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                    const SizedBox(height: 8),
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
                              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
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
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('3) رابط MCP الجاهز بضغطة (لـ Claude و Antigravity)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                    const SizedBox(height: 6),
                    const Text(
                      'في Claude افتح Settings → Plugins/Connectors → Add custom connector والصق الرابط ده مباشرة (مربوط بتوكنك تلقائياً بدون OAuth).',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _copyMcpUrl,
                        icon: const Icon(Icons.extension_outlined, size: 18),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.badgeBlue,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        label: const Text('نسخ رابط MCP الجاهز (Add Custom Connector)'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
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
