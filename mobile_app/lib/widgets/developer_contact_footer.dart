import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';

class DeveloperContactFooter extends StatelessWidget {
  const DeveloperContactFooter({super.key});

  static const String phoneDisplay = '01094392698';
  static const String whatsappUrl = 'https://wa.me/201094392698';

  Future<void> _openWhatsApp() async {
    final uri = Uri.parse(whatsappUrl);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await launchUrl(Uri.parse('tel:$phoneDisplay'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 14),
      decoration: const BoxDecoration(
        color: AppColors.surfaceGray,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: InkWell(
        onTap: _openWhatsApp,
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.support_agent_rounded, size: 16, color: AppColors.emeraldDark),
            SizedBox(width: 6),
            Text(
              'التواصل مع المطور: ',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
            ),
            Text(
              phoneDisplay,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.emeraldDark,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
