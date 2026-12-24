import 'package:flutter/material.dart';
import 'screens/auth_screen.dart';
import 'screens/home_shell.dart';
import 'services/api_service.dart';
import 'services/notification_service.dart';
import 'services/sync_service.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
final ValueNotifier<(String route, String? entityId)?> pendingNotificationRoute =
    ValueNotifier(null);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await ApiService.restoreSession();
  } catch (_) {}

  try {
    await SyncService.init();
  } catch (_) {}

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
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'LifeSync',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: _isAuthenticated ? const HomeShell() : const AuthScreen(),
    );
  }
}