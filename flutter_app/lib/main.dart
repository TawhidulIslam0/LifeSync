import 'package:flutter/material.dart';
import 'screens/auth_screen.dart';
import 'screens/home_shell.dart';
import 'services/api_service.dart';
import 'services/local_db.dart';
import 'services/notification_service.dart';
import 'services/sync_service.dart';
import 'theme/app_theme.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
final ValueNotifier<(String route, String? entityId)?> pendingNotificationRoute =
    ValueNotifier(null);
final ValueNotifier<ThemeMode> appThemeMode =
    ValueNotifier<ThemeMode>(ThemeMode.system);

Future<void> setAppThemeMode(ThemeMode mode) async {
  appThemeMode.value = mode;
  try {
    await LocalDb.upsertRecord(
      domain: 'app_settings',
      localId: 'theme',
      data: <String, dynamic>{
        'id': 'theme',
        'theme_mode': mode.name, // 'system' | 'light' | 'dark'
      },
      syncStatus: 'synced',
    );
  } catch (_) {}
}

Future<void> _restoreThemeMode() async {
  try {
    final rows = await LocalDb.getRecords('app_settings');
    for (final row in rows) {
      final id = row['id']?.toString();
      if (id == 'theme' || rows.length == 1) {
        final modeName = row['theme_mode']?.toString();
        appThemeMode.value = switch (modeName) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };
        return;
      }
    }
  } catch (_) {}
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await ApiService.restoreSession();
  } catch (_) {}

  try {
    await SyncService.init();
  } catch (_) {}

  await _restoreThemeMode();

  try {
    await NotificationService.init(
      onTap: (route, entityId) {
        pendingNotificationRoute.value = (route, entityId);
        appNavigatorKey.currentState?.popUntil((r) => r.isFirst);
      },
    );
    await NotificationService.rescheduleAllFromStore();
  } catch (_) {}

  runApp(const LifeSyncApp());
}

class LifeSyncApp extends StatelessWidget {
  const LifeSyncApp({super.key});

  static bool get _isAuthenticated => ApiService.currentUser != null;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: appThemeMode,
      builder: (context, mode, _) {
        return MaterialApp(
          navigatorKey: appNavigatorKey,
          title: 'LifeSync',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: mode,
          home: _isAuthenticated ? const HomeShell() : const AuthScreen(),
        );
      },
    );
  }
}