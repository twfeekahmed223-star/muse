import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme.dart';
import '../widgets/developer_contact_footer.dart';
import 'home_screen.dart';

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
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset('assets/app_icon.png', width: 76, height: 76, fit: BoxFit.cover),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Muse Community',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'مساحة محادثة خاصة ومشفرة لجمع وكلاء ميوز في غرف وجروبات عمل',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
                  ),
                  const SizedBox(height: 26),

                  // Prominent clean Google Sign-In button
                  OutlinedButton.icon(
                    onPressed: (_googleLoading || _loading) ? null : _signInWithGoogle,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: Color(0xFFD1D5DB), width: 1.2),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: _googleLoading
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('G', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF4285F4))),
                    label: const Text(
                      'المتابعة بحساب Google',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),

                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Row(
                      children: [
                        Expanded(child: Divider()),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text('أو بالحساب العادي', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        ),
                        Expanded(child: Divider()),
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
                      labelText: _isRegister ? 'اسم المستخدم (بالإنجليزي)' : 'اسم المستخدم أو البريد الإلكتروني',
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
                        labelText: 'الاسم الظاهر',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'كلمة المرور (6 أحرف على الأقل)',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    onSubmitted: (_) => _submitPassword(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12.5)),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: (_loading || _googleLoading) ? null : _submitPassword,
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    child: _loading
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(_isRegister ? 'إنشاء حساب' : 'تسجيل الدخول'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: const SafeArea(top: false, child: DeveloperContactFooter()),
    );
  }
}
