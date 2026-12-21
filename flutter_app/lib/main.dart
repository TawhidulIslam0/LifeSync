import 'package:flutter/material.dart';
import 'services/api_service.dart';
import 'screens/auth_screen.dart';
import 'screens/home_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiService.restoreSession();
  runApp(const LifeSyncApp());
}

class LifeSyncApp extends StatelessWidget {
  const LifeSyncApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'LifeSync', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF5267D8), brightness: Brightness.light), useMaterial3: true, scaffoldBackgroundColor: const Color(0xFFF7F8FC), cardTheme: const CardThemeData(elevation: 0, color: Colors.white, margin: EdgeInsets.zero)),
    home: ApiService.currentUser == null ? const AuthScreen() : const HomeShell(),
  );
}
