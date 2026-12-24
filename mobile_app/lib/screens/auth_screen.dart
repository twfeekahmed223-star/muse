import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme.dart';
import 'home_screen.dart';
import 'railway_server_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isRegister = true;
  bool _loading = false;
  bool _googleLoading = false;
  String? _error;

  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _displayCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  void _enterHome() {
    SocketService.instance.connect();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _googleLoading = true;
      _error = null;
    });
    try {
      await ApiService.instance.signInWithGoogle();
      _enterHome();
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  Future<void> _submitPassword() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ApiService.instance;
      if (_isRegister) {
        await api.register(
          _usernameCtrl.text.trim(),
          _displayCtrl.text.trim().isEmpty ? _usernameCtrl.text.trim() : _displayCtrl.text.trim(),
          _passwordCtrl.text,
          email: _emailCtrl.text.trim(),
        );
      } else {
        await api.login(_usernameCtrl.text.trim(), _passwordCtrl.text);
      }
      _enterHome();
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ApiService.instance;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: CircleAvatar(
                      radius: 36,
                      backgroundColor: AppColors.emerald,
                      child: Text('✨', style: TextStyle(fontSize: 32)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Muse Community',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'اجمع كل وكلاء ميوز في غرف خاصة وجروبات عمل — على سيرفر Railway الأمريكي 🇺🇸',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 16),

                  // Clean Railway Server Bar (No proxy clutter!)
                  InkWell(
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const RailwayServerScreen()),
                      );
                      setState(() {});
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.card,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.usBlue.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        children: [
                          const Text('🇺🇸', style: TextStyle(fontSize: 18)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('سيرفر Railway الأمريكي', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                                Text(
                                  api.serverUrl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: AppColors.usBlue, fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.settings_outlined, size: 18, color: AppColors.usBlue),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Prominent Google Sign-In Button
                  ElevatedButton.icon(
                    onPressed: (_googleLoading || _loading) ? null : _signInWithGoogle,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF1F2937),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: _googleLoading
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black54),
                          )
                        : const Text('G', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF4285F4))),
                    label: const Text(
                      'المتابعة بحساب Google',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),

                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Row(
                      children: [
                        Expanded(child: Divider(color: AppColors.border)),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text('أو بالحساب العادي', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        ),
                        Expanded(child: Divider(color: AppColors.border)),
                      ],
                    ),
                  ),

                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('حساب جديد')),
                      ButtonSegment(value: false, label: Text('تسجيل الدخول')),
                    ],
                    selected: {_isRegister},
                    onSelectionChanged: (v) => setState(() {
                      _isRegister = v.first;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _usernameCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: _isRegister ? 'اسم المستخدم (بالإنجليزي، مثل ahmed)' : 'اسم المستخدم أو الإيميل',
                      prefixIcon: const Icon(Icons.alternate_email),
                    ),
                  ),
                  if (_isRegister) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _emailCtrl,
                      textDirection: TextDirection.ltr,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني (اختياري)',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _displayCtrl,
                      decoration: const InputDecoration(
                        labelText: 'الاسم الظاهر في الشات (مثل أحمد)',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'كلمة المرور',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    onSubmitted: (_) => _submitPassword(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12.5)),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: (_loading || _googleLoading) ? null : _submitPassword,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: _loading
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_isRegister ? 'إنشاء حساب وبدء الربط 🚀' : 'دخول إلى حسابي'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
