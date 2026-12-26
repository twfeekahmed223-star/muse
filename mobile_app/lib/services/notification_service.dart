import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../theme/app_theme.dart';

/// WhatsApp-style Android/iOS Local Push Notification Service.
/// Uses proper transparent monochrome `ic_stat_muse` small icon tinted emerald
/// + full-color `@mipmap/ic_launcher` large icon in the notification card.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  String? activeRoomId;
  bool isAppInForeground = true;

  static const _channelId = 'muse_community_messages';
  static const _channelName = 'رسائل وإشعارات Muse Community';

  Future<void> init() async {
    if (kIsWeb || _initialized) return;
    try {
      const androidInit = AndroidInitializationSettings('ic_stat_muse');
      const iosInit = DarwinInitializationSettings();
      const settings = InitializationSettings(android: androidInit, iOS: iosInit);
      await _plugin.initialize(settings);

      final androidImpl = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: 'إشعارات الرسائل الجديدة وطلبات الانضمام للجروبات',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        ),
      );
      _initialized = true;
    } catch (_) {}
  }

  Future<void> showMessageNotification({
    required String roomId,
    required String title,
    required String body,
  }) async {
    if (kIsWeb || !_initialized) return;
    if (isAppInForeground && activeRoomId == roomId) return;

    try {
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          icon: 'ic_stat_muse',
          color: AppColors.emerald,
          largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true, presentBadge: true),
      );

      final notifId = roomId.hashCode & 0x7FFFFFFF;
      await _plugin.show(notifId, title, body, details);
    } catch (_) {}
  }

  Future<void> showInviteNotification({
    required String inviteId,
    required String roomName,
    required String inviterName,
  }) async {
    if (kIsWeb || !_initialized) return;
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          icon: 'ic_stat_muse',
          color: AppColors.emerald,
          largeIcon: DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
        ),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
      );
      final notifId = inviteId.hashCode & 0x7FFFFFFF;
      await _plugin.show(
        notifId,
        'دعوة جديدة لجروب "$roomName"',
        'دعاك $inviterName للانضمام — افتح الإشعارات للقبول أو الرفض',
        details,
      );
    } catch (_) {}
  }
}
