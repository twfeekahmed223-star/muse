import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/api_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme.dart';

class RailwayServerScreen extends StatefulWidget {
  const RailwayServerScreen({super.key});

  @override
  State<RailwayServerScreen> createState() => _RailwayServerScreenState();
}

class _RailwayServerScreenState extends State<RailwayServerScreen> {
  final _serverCtrl = TextEditingController();
  final _googleClientCtrl = TextEditingController();

  bool _checking = false;
  ServerRegionInfo? _region;
  String? _error;

  @override
  void initState() {
    super.initState();
    final api = ApiService.instance;
    _serverCtrl.text = api.serverUrl;
    _googleClientCtrl.text = api.googleWebClientId;
    _region = api.lastRegionInfo;
    _verifyServer();
  }

  Future<void> _verifyServer() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final info = await ApiService.instance.checkServerRegion();
      if (mounted) setState(() => _region = info);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'تعذر الاتصال بالسيرفر: ${e.toString().replaceFirst('Exception: ', '')}');
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _save() async {
    await ApiService.instance.saveServerConfig(
      newServerUrl: _serverCtrl.text,
      newGoogleWebClientId: _googleClientCtrl.text,
    );
    if (ApiService.instance.token != null) {
      SocketService.instance.connect();
    }
    await _verifyServer();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حفظ إعدادات سيرفر Railway بنجاح ✅')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _region;
    final isUs = r?.isUsServer == true;

    return Scaffold(
      appBar: AppBar(title: const Text('🇺🇸 سيرفر Railway الأمريكي')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isUs ? Icons.cloud_done_rounded : Icons.cloud_queue_rounded,
                        color: isUs ? AppColors.emerald : AppColors.usBlue,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isUs ? 'متصل بسيرفر Railway أمريكي 100% 🇺🇸' : 'حالة السيرفر الحالي',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                            ),
                            Text(
                              r != null
                                  ? '${r.cloudProvider} • ${r.databaseEngine} • ${r.latencyMs}ms'
                                  : 'جاري فحص الاتصال...',
                              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _checking ? null : _verifyServer,
                        icon: _checking
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  if (r != null) ...[
                    const Divider(height: 22),
                    Text('IP السيرفر: ${r.publicIp} (${r.countryCode})', style: const TextStyle(fontSize: 13)),
                    const SizedBox(height: 4),
                    Text('قاعدة البيانات: ${r.databaseEngine}', style: const TextStyle(fontSize: 13, color: AppColors.usBlue)),
                    const SizedBox(height: 6),
                    Text(
                      r.recommendationAr,
                      style: TextStyle(fontSize: 12.5, color: isUs ? AppColors.emerald : AppColors.warning),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12.5)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('رابط سيرفر Railway الخاص بك', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  const Text(
                    'طالما السيرفر مرفوع على Railway في أمريكا، مش محتاج أي بروكسي أو VPN — كل اتصالات ميوز بتخرج تلقائياً بـ IP أمريكي.',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _serverCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'Railway Server URL',
                      hintText: 'https://muse-community-production.up.railway.app',
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('معرف تسجيل جوجل (Google Web Client ID)', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  const Text(
                    'ضعه هنا (أو في AppConfig قبل بناء الـ APK) لتفعيل تسجيل الدخول بـ Google على الأندرويد والتحقق الآمن على Railway.',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _googleClientCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'Google Web Client ID',
                      hintText: '1234567890-xxxxx.apps.googleusercontent.com',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_rounded),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
            label: const Text('حفظ وفحص السيرفر'),
          ),
        ],
      ),
    );
  }
}
