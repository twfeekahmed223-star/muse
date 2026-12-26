import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../theme/app_theme.dart';

/// Reliable WhatsApp-style Android/iOS Local Notification Service.
/// Uses `ic_stat_muse` (monochrome drawable) for status bar + `ic_notif_large` (res/drawable) for large icon.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  String? activeRoomId;
  bool isAppInForeground = true;

  /// Tracks already-notified message IDs so socket + polling fallback never double-notify.
  final Set<String> _notifiedMsgIds = {};

  static const _channelId = 'muse_community_messages_v2';
  static const _channelName = 'رسائل Muse Community';

  Future<void> init() async {
    if (kIsWeb || _initialized) return;
    try {
      const androidInit = AndroidInitializationSettings('ic_stat_muse');
      const iosInit = DarwinInitializationSettings();
      const settings = InitializationSettings(android: androidInit, iOS: iosInit);
      await _plugin.initialize(settings);

      final androidImpl = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: 'إشعارات الرسائل الجديدة وطلبات الانضمام للجروبات',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          showBadge: true,
        ),
      );
      await androidImpl?.requestNotificationsPermission();
      _initialized = true;
    } catch (_) {}
  }

  Future<bool> requestPermission() async {
    if (kIsWeb) return false;
    await init();
    try {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final granted = await androidImpl?.requestNotificationsPermission();
      return granted ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<void> showMessageNotification({
    required String messageId,
    required String roomId,
    required String title,
    required String body,
  }) async {
    if (kIsWeb) return;
    if (!_initialized) await init();
    if (isAppInForeground && activeRoomId == roomId) return;
    if (_notifiedMsgIds.contains(messageId)) return;
    _notifiedMsgIds.add(messageId);
    if (_notifiedMsgIds.length > 300) {
      _notifiedMsgIds.remove(_notifiedMsgIds.first);
    }

    try {
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          icon: 'ic_stat_muse',
          color: AppColors.emerald,
          largeIcon: const DrawableResourceAndroidBitmap('ic_notif_large'),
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
    if (kIsWeb) return;
    if (!_initialized) await init();
    if (_notifiedMsgIds.contains('inv:$inviteId')) return;
    _notifiedMsgIds.add('inv:$inviteId');

    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          icon: 'ic_stat_muse',
          color: AppColors.emerald,
          largeIcon: DrawableResourceAndroidBitmap('ic_notif_large'),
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

  Future<void> sendTestNotification() async {
    if (kIsWeb) return;
    await requestPermission();
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          icon: 'ic_stat_muse',
          color: AppColors.emerald,
          largeIcon: DrawableResourceAndroidBitmap('ic_notif_large'),
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
        ),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
      );
      await _plugin.show(
        999999,
        'Muse Community',
        'الإشعارات تعمل بنجاح وبصوت وتنبيه فوري!',
        details,
      );
    } catch (_) {}
  }
}
