import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/muse_avatar.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _nameCtrl = TextEditingController();
  bool _saving = false;
  String _selectedAvatarKey = '';

  @override
  void initState() {
    super.initState();
    final me = ApiService.instance.currentUser;
    _nameCtrl.text = me?.displayName ?? '';
    if (me != null && me.avatarUrl.startsWith('asset:')) {
      _selectedAvatarKey = me.avatarUrl.substring(6);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhotoFromGallery() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    if (f.bytes == null) return;
    setState(() => _saving = true);
    try {
      await ApiService.instance.uploadMyAvatar(f.name, f.bytes!);
      if (mounted) {
        setState(() => _selectedAvatarKey = '');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تحديث صورتك الشخصية بنجاح'), backgroundColor: AppColors.emeraldDark),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveNameAndAvatar() async {
    setState(() => _saving = true);
    try {
      await ApiService.instance.updateMyProfile(
        displayName: _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : null,
        avatarKey: _selectedAvatarKey.isNotEmpty ? _selectedAvatarKey : null,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ بياناتك وصورتك بنجاح'), backgroundColor: AppColors.emeraldDark),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ApiService.instance.currentUser;
    final previewUrl = _selectedAvatarKey.isNotEmpty ? 'asset:$_selectedAvatarKey' : (me?.avatarUrl ?? '');

    return Scaffold(
      appBar: AppBar(title: const Text('صورتي وملفي الشخصي')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: Stack(
              children: [
                MuseAvatar(
                  networkUrl: previewUrl,
                  fallbackLetter: me?.displayName ?? 'U',
                  radius: 50,
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: AppColors.emerald,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.camera_alt_outlined, color: Colors.white, size: 18),
                      onPressed: _saving ? null : _pickPhotoFromGallery,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: OutlinedButton.icon(
              onPressed: _saving ? null : _pickPhotoFromGallery,
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text('اختيار صورة من هاتفك'),
            ),
          ),
          const SizedBox(height: 18),
          const Text('أو اختر أفاتار جاهز لصورتك:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceGray,
              borderRadius: BorderRadius.circular(16),
            ),
            child: MuseAvatarPicker(
              selectedKey: _selectedAvatarKey,
              onSelected: (k) => setState(() => _selectedAvatarKey = k),
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'الاسم الظاهر في الشات',
              prefixIcon: Icon(Icons.person_outline),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _saving ? null : _saveNameAndAvatar,
            icon: const Icon(Icons.check_rounded),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
            label: _saving
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('حفظ التغييرات'),
          ),
        ],
      ),
    );
  }
}
