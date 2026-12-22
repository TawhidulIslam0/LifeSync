import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

typedef NotificationTapHandler = void Function(String route, String? entityId);

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static NotificationTapHandler? _onTap;
  static bool _initialized = false;

  static const _channels = <String, (String name, String desc)>{
    'lifesync_tasks': ('Task Reminders', 'Due dates and recurring task alerts'),
    'lifesync_habits': ('Habit Reminders', 'Daily and weekly habit check-ins'),
    'lifesync_bills': ('Bill & Expense Alerts', 'Upcoming bills and budget reminders'),
    'lifesync_shopping': ('Shopping Reminders', 'List reminders when you head out'),
  };

  static Future<void> init({NotificationTapHandler? onTap}) async {
    _onTap = onTap;
    if (_initialized) return;

    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('America/New_York'));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);

    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (resp) {
        final raw = resp.payload;
        if (raw == null || raw.isEmpty) return;
        try {
          final data = jsonDecode(raw) as Map<String, dynamic>;
          _onTap?.call(
            (data['route'] ?? '/tasks').toString(),
            data['entityId']?.toString(),
          );
        } catch (_) {}
      },
    );

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await androidPlugin.requestNotificationsPermission();
      for (final entry in _channels.entries) {
        await androidPlugin.createNotificationChannel(
          AndroidNotificationChannel(
            entry.key,
            entry.value.$1,
            description: entry.value.$2,
            importance: Importance.high,
          ),
        );
      }
    }

    _initialized = true;
  }

  static Future<bool> isCategoryEnabled(String categoryKey) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('notif_enabled_$categoryKey') ?? true;
  }

  static Future<void> setCategoryEnabled(String categoryKey, bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notif_enabled_$categoryKey', enabled);
    if (!enabled) {
      await cancelByPrefix(categoryKey);
    }
  }

  static int notificationIdFor(String key) => key.hashCode & 0x7fffffff;

  static Future<void> scheduleReminder({
    required String idKey,
    required String categoryKey,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required String route,
    String? entityId,
  }) async {
    await init();
    if (!await isCategoryEnabled(categoryKey)) return;
    if (!scheduledAt.isAfter(DateTime.now())) return;

    final channelId =
        _channels.containsKey(categoryKey) ? categoryKey : 'lifesync_tasks';
    final channelName = _channels[channelId]!.$1;
    final tzDate = tz.TZDateTime.from(scheduledAt, tz.local);

    await _plugin.zonedSchedule(
      id: notificationIdFor(idKey),
      title: title,
      body: body,
      scheduledDate: tzDate,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: jsonEncode({'route': route, 'entityId': entityId}),
    );
  }

  static Future<void> cancel(String idKey) async {
    await init();
    await _plugin.cancel(id: notificationIdFor(idKey));
  }

  static Future<void> cancelByPrefix(String prefix) async {
    await init();
    final pending = await _plugin.pendingNotificationRequests();
    for (final req in pending) {
      if (req.payload != null && req.payload!.contains('"route":"/$prefix"')) {
        await _plugin.cancel(id: req.id);
      }
    }
  }
}