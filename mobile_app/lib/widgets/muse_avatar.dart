import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

const List<String> kMuseAvatarKeys = [
  'muse_01', 'muse_02', 'muse_03', 'muse_04', 'muse_05', 'muse_06',
  'muse_07', 'muse_08', 'muse_09', 'muse_10', 'muse_11', 'muse_12',
  'muse_13', 'muse_14', 'muse_15', 'muse_16', 'muse_17', 'muse_18',
  'muse_19', 'muse_20', 'muse_21', 'muse_22', 'muse_23', 'muse_24',
];

String normalizeAvatarKey(String? raw) {
  if (raw != null && kMuseAvatarKeys.contains(raw)) return raw;
  return 'muse_01';
}

class MuseAvatar extends StatelessWidget {
  final String? avatarKey;
  final String? networkUrl;
  final String? fallbackLetter;
  final double radius;
  final bool showOnlineDot;

  const MuseAvatar({
    super.key,
    this.avatarKey,
    this.networkUrl,
    this.fallbackLetter,
    this.radius = 24,
    this.showOnlineDot = false,
  });

  @override
  Widget build(BuildContext context) {
    Widget avatar;
    final rawNet = (networkUrl ?? '').trim();

    if (rawNet.startsWith('asset:')) {
      final k = normalizeAvatarKey(rawNet.substring(6));
      avatar = CircleAvatar(
        radius: radius,
        backgroundColor: AppColors.surfaceGray,
        backgroundImage: AssetImage('assets/avatars/$k.png'),
      );
    } else if (rawNet.isNotEmpty) {
      final resolved = ApiService.instance.resolveMediaUrl(rawNet);
      avatar = CircleAvatar(
        radius: radius,
        backgroundColor: AppColors.surfaceGray,
        backgroundImage: NetworkImage(resolved),
      );
    } else if (avatarKey != null && kMuseAvatarKeys.contains(avatarKey)) {
      avatar = CircleAvatar(
        radius: radius,
        backgroundColor: AppColors.surfaceGray,
        backgroundImage: AssetImage('assets/avatars/$avatarKey.png'),
      );
    } else if (fallbackLetter != null && fallbackLetter!.isNotEmpty) {
      avatar = CircleAvatar(
        radius: radius,
        backgroundColor: AppColors.emerald.withValues(alpha: 0.14),
        child: Text(
          fallbackLetter!.characters.first.toUpperCase(),
          style: TextStyle(
            color: AppColors.emeraldDark,
            fontWeight: FontWeight.bold,
            fontSize: radius * 0.78,
          ),
        ),
      );
    } else {
      avatar = CircleAvatar(
        radius: radius,
        backgroundColor: AppColors.surfaceGray,
        backgroundImage: const AssetImage('assets/avatars/muse_01.png'),
      );
    }

    if (!showOnlineDot) return avatar;

    return Stack(
      children: [
        avatar,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: radius * 0.52,
            height: radius * 0.52,
            decoration: BoxDecoration(
              color: const Color(0xFF22C55E),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

class MuseAvatarPicker extends StatelessWidget {
  final String selectedKey;
  final ValueChanged<String> onSelected;

  const MuseAvatarPicker({
    super.key,
    required this.selectedKey,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 224,
      child: GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 6,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: kMuseAvatarKeys.length,
        itemBuilder: (_, i) {
          final key = kMuseAvatarKeys[i];
          final isSel = key == selectedKey;
          return GestureDetector(
            onTap: () => onSelected(key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSel ? AppColors.emerald : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: ClipOval(
                child: Image.asset(
                  'assets/avatars/$key.png',
                  fit: BoxFit.cover,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
