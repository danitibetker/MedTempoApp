import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Local notifications only — no server, no account. On Android uses exact
/// alarms when permitted (SCHEDULE_EXACT_ALARM / USE_EXACT_ALARM policy must
/// be declared in Play Console); falls back to inexact if not granted.
/// On iOS uses UNUserNotificationCenter via the plugin; the user must grant
/// permission. Delivery is never guaranteed by the OS — documented in docs.
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool ready = false;

  Future<void> init() async {
    tzdata.initializeTimeZones();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: ios),
    );
    ready = true;
  }

  Future<bool> requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    var granted = true;
    if (android != null) {
      granted = await android.requestNotificationsPermission() ?? false;
      await android.requestExactAlarmsPermission();
    }
    if (ios != null) {
      granted = await ios.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    }
    return granted;
  }

  Future<void> scheduleDose({
    required int id,
    required String title,
    required String body,
    required DateTime when,
  }) async {
    if (!ready || when.isBefore(DateTime.now())) return;
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(when, tz.local),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'medtempo_doses', 'תזכורות תרופות',
          channelDescription: 'תזכורת בשעת נטילת תרופה',
          importance: Importance.max,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true, presentBadge: true, presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  Future<void> cancelAll() => _plugin.cancelAll();

  Future<void> testNotification() async {
    if (!ready) return;
    await _plugin.show(
      999999,
      'MedTempo',
      'זו התראת בדיקה — אם ראית אותה, ההתראות עובדות במכשיר הזה.',
      const NotificationDetails(
        android: AndroidNotificationDetails('medtempo_doses', 'תזכורות תרופות',
            importance: Importance.max, priority: Priority.high),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
      ),
    );
  }
}
