import 'package:flutter/material.dart';
import '../main.dart';
import '../services/api_service.dart';
import '../services/notification_service.dart';
import 'auth_screen.dart';
import 'dashboard_screen.dart';
import 'expenses_screen.dart';
import 'habits_screen.dart';
import 'notification_settings_screen.dart';
import 'shopping_screen.dart';
import 'tasks_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _pages = [
    DashboardScreen(),
    TasksScreen(),
    HabitsScreen(),
    ExpensesScreen(),
    ShoppingScreen(),
  ];

  static const _titles = [
    'Today',
    'Tasks',
    'Habits',
    'Money',
    'Shopping',
  ];

  @override
  void initState() {
    super.initState();
    NotificationService.init(onTap: _handleNotificationTap);
    pendingNotificationRoute.addListener(_onPendingRoute);
    _onPendingRoute();
  }

  @override
  void dispose() {
    pendingNotificationRoute.removeListener(_onPendingRoute);
    super.dispose();
  }

  void _onPendingRoute() {
    final pending = pendingNotificationRoute.value;
    if (pending == null) return;
    _handleNotificationTap(pending.$1, pending.$2);
    pendingNotificationRoute.value = null;
  }

  void _handleNotificationTap(String route, String? entityId) {
    if (!mounted) return;
    setState(() {
      switch (route) {
        case '/tasks':
          _index = 1;
          break;
        case '/habits':
          _index = 2;
          break;
        case '/bills':
        case '/expenses':
          _index = 3;
          break;
        case '/shopping':
          _index = 4;
          break;
        default:
          _index = 0;
          break;
      }
    });
  }

  Future<void> _onMenuSelected(String value) async {
    if (value == 'notifications') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const NotificationSettingsScreen(),
        ),
      );
      return;
    }

    if (value == 'logout') {
      final nav = Navigator.of(context);
      await ApiService.signOut();
      if (!mounted) return;
      nav.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
        (r) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Icon(Icons.auto_awesome_rounded, color: primary),
            const SizedBox(width: 9),
            Text(
              _titles[_index],
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: _onMenuSelected,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'notifications',
                child: Row(
                  children: [
                    Icon(Icons.notifications_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Notifications'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout, size: 18),
                    SizedBox(width: 8),
                    Text('Sign out'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (v) => setState(() => _index = v),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.checklist_outlined),
            selectedIcon: Icon(Icons.checklist),
            label: 'Tasks',
          ),
          NavigationDestination(
            icon: Icon(Icons.flag_outlined),
            selectedIcon: Icon(Icons.flag),
            label: 'Habits',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Money',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            selectedIcon: Icon(Icons.shopping_basket),
            label: 'Shopping',
          ),
        ],
      ),
    );
  }
}