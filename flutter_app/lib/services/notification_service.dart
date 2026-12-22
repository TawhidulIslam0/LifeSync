import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

typedef NotificationTapHandler = void Function(String route, String? entityId);

class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static NotificationTapHandler? _onTap;
  static bool _initialized = false;

  static const String _storeKey = 'lifesync_scheduled_reminders';

  static const Map<String, (String name, String desc, String route)> channels = {
    'lifesync_tasks': (
      'Task Reminders',
      'Task deadlines and recurring task alerts',
      '/tasks',
    ),
    'lifesync_habits': (
      'Habit Reminders',
      'Daily and weekly habit check-ins',
      '/habits',
    ),
    'lifesync_bills': (
      'Bill & Expense Alerts',
      'Upcoming bills and budget reminders',
      '/bills',
    ),
    'lifesync_shopping': (
      'Shopping Reminders',
      'Shopping list reminders',
      '/shopping',
    ),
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
      onDidReceiveNotificationResponse: _handleResponse,
    );

    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true &&
        launchDetails?.notificationResponse != null) {
      _handleResponse(launchDetails!.notificationResponse!);
    }

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await androidPlugin.requestNotificationsPermission();
      for (final entry in channels.entries) {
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

  static void _handleResponse(NotificationResponse resp) {
    final raw = resp.payload;
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      _onTap?.call(
        (data['route'] ?? '/tasks').toString(),
        data['entityId']?.toString(),
      );
    } catch (_) {}
  }

  static Future<bool> isCategoryEnabled(String categoryKey) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('notif_enabled_$categoryKey') ?? true;
  }

  static Future<void> setCategoryEnabled(String categoryKey, bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notif_enabled_$categoryKey', enabled);
    if (!enabled) {
      await cancelByCategory(categoryKey);
    }
  }

  static int notificationIdFor(String key) => key.hashCode & 0x7fffffff;

  static NotificationDetails _detailsFor(String categoryKey) {
    final channelId =
        channels.containsKey(categoryKey) ? categoryKey : 'lifesync_tasks';
    final info = channels[channelId]!;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        info.$1,
        channelDescription: info.$2,
        importance: Importance.high,
        priority: Priority.high,
        actions: const [
          AndroidNotificationAction(
            'open_item',
            'Open',
            showsUserInterface: true,
          ),
        ],
      ),
    );
  }

  static Future<void> showNow({
    required String idKey,
    required String categoryKey,
    required String title,
    required String body,
    required String route,
    String? entityId,
  }) async {
    await init();
    if (!await isCategoryEnabled(categoryKey)) return;
    await _plugin.show(
      id: notificationIdFor(idKey),
      title: title,
      body: body,
      notificationDetails: _detailsFor(categoryKey),
      payload: jsonEncode({
        'idKey': idKey,
        'categoryKey': categoryKey,
        'route': route,
        'entityId': entityId,
      }),
    );
  }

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

    final tzDate = tz.TZDateTime.from(scheduledAt, tz.local);
    final payload = jsonEncode({
      'idKey': idKey,
      'categoryKey': categoryKey,
      'route': route,
      'entityId': entityId,
    });

    await _plugin.zonedSchedule(
      id: notificationIdFor(idKey),
      title: title,
      body: body,
      scheduledDate: tzDate,
      notificationDetails: _detailsFor(categoryKey),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );

    await _saveEntry(idKey, {
      'idKey': idKey,
      'categoryKey': categoryKey,
      'title': title,
      'body': body,
      'scheduledAt': scheduledAt.toIso8601String(),
      'route': route,
      'entityId': entityId,
      'repeat': 'once',
    });
  }

  static Future<void> scheduleDaily({
    required String idKey,
    required String categoryKey,
    required String title,
    required String body,
    required int hour,
    required int minute,
    required String route,
    String? entityId,
  }) async {
    await init();
    if (!await isCategoryEnabled(categoryKey)) return;

    final now = tz.TZDateTime.now(tz.local);
    var tzDate =
        tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (!tzDate.isAfter(now)) {
      tzDate = tzDate.add(const Duration(days: 1));
    }

    final payload = jsonEncode({
      'idKey': idKey,
      'categoryKey': categoryKey,
      'route': route,
      'entityId': entityId,
    });

    await _plugin.zonedSchedule(
      id: notificationIdFor(idKey),
      title: title,
      body: body,
      scheduledDate: tzDate,
      notificationDetails: _detailsFor(categoryKey),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: payload,
    );

    await _saveEntry(idKey, {
      'idKey': idKey,
      'categoryKey': categoryKey,
      'title': title,
      'body': body,
      'hour': hour,
      'minute': minute,
      'route': route,
      'entityId': entityId,
      'repeat': 'daily',
    });
  }

  static Future<void> scheduleWeekly({
    required String idKey,
    required String categoryKey,
    required String title,
    required String body,
    required int weekday, // 1 = Mon ... 7 = Sun
    required int hour,
    required int minute,
    required String route,
    String? entityId,
  }) async {
    await init();
    if (!await isCategoryEnabled(categoryKey)) return;

    final now = tz.TZDateTime.now(tz.local);
    var tzDate =
        tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    while (tzDate.weekday != weekday || !tzDate.isAfter(now)) {
      tzDate = tzDate.add(const Duration(days: 1));
    }

    final payload = jsonEncode({
      'idKey': idKey,
      'categoryKey': categoryKey,
      'route': route,
      'entityId': entityId,
    });

    await _plugin.zonedSchedule(
      id: notificationIdFor(idKey),
      title: title,
      body: body,
      scheduledDate: tzDate,
      notificationDetails: _detailsFor(categoryKey),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
      payload: payload,
    );

    await _saveEntry(idKey, {
      'idKey': idKey,
      'categoryKey': categoryKey,
      'title': title,
      'body': body,
      'weekday': weekday,
      'hour': hour,
      'minute': minute,
      'route': route,
      'entityId': entityId,
      'repeat': 'weekly',
    });
  }

  static Future<void> cancel(String idKey) async {
    await init();
    await _plugin.cancel(id: notificationIdFor(idKey));
    await _removeEntry(idKey);
  }

  static Future<void> cancelByCategory(String categoryKey) async {
    await init();
    final pending = await _plugin.pendingNotificationRequests();
    for (final req in pending) {
      final raw = req.payload;
      if (raw == null) continue;
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        if (data['categoryKey'] == categoryKey) {
          await _plugin.cancel(id: req.id);
        }
      } catch (_) {}
    }
    final store = await _readStore();
    store.removeWhere((_, value) =>
        value is Map && value['categoryKey']?.toString() == categoryKey);
    await _writeStore(store);
  }

  static Future<void> rescheduleAllFromStore() async {
    await init();
    final store = await _readStore();
    for (final entry in store.values) {
      if (entry is! Map) continue;
      final m = Map<String, dynamic>.from(entry);
      final categoryKey = m['categoryKey']?.toString() ?? 'lifesync_tasks';
      if (!await isCategoryEnabled(categoryKey)) continue;

      final repeat = m['repeat']?.toString() ?? 'once';
      if (repeat == 'daily') {
        await scheduleDaily(
          idKey: m['idKey'].toString(),
          categoryKey: categoryKey,
          title: m['title'].toString(),
          body: m['body'].toString(),
          hour: (m['hour'] as num).toInt(),
          minute: (m['minute'] as num).toInt(),
          route: m['route'].toString(),
          entityId: m['entityId']?.toString(),
        );
      } else if (repeat == 'weekly') {
        await scheduleWeekly(
          idKey: m['idKey'].toString(),
          categoryKey: categoryKey,
          title: m['title'].toString(),
          body: m['body'].toString(),
          weekday: (m['weekday'] as num).toInt(),
          hour: (m['hour'] as num).toInt(),
          minute: (m['minute'] as num).toInt(),
          route: m['route'].toString(),
          entityId: m['entityId']?.toString(),
        );
      } else {
        final dt = DateTime.tryParse(m['scheduledAt']?.toString() ?? '');
        if (dt != null && dt.isAfter(DateTime.now())) {
          await scheduleReminder(
            idKey: m['idKey'].toString(),
            categoryKey: categoryKey,
            title: m['title'].toString(),
            body: m['body'].toString(),
            scheduledAt: dt,
            route: m['route'].toString(),
            entityId: m['entityId']?.toString(),
          );
        }
      }
    }
  }

  static Future<Map<String, dynamic>> _readStore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storeKey);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static Future<void> _writeStore(Map<String, dynamic> store) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storeKey, jsonEncode(store));
  }

  static Future<void> _saveEntry(String idKey, Map<String, dynamic> data) async {
    final store = await _readStore();
    store[idKey] = data;
    await _writeStore(store);
  }

  static Future<void> _removeEntry(String idKey) async {
    final store = await _readStore();
    store.remove(idKey);
    await _writeStore(store);
  }
}