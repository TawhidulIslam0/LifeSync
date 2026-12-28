// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import '../main.dart';
import '../models/calendar_entry.dart';
import '../services/api_service.dart';
import '../services/backup_service.dart';
import '../services/calendar_export_service.dart';
import '../services/calendar_service.dart';
import '../services/notification_service.dart';
import '../services/sync_service.dart';
import 'auth_screen.dart';
import 'calendar_screen.dart';
import 'dashboard_screen.dart';
import 'expenses_screen.dart';
import 'habits_screen.dart';
import 'notification_settings_screen.dart';
import 'notes_screen.dart';
import 'search_screen.dart';
import 'shopping_screen.dart';
import 'tasks_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  final CalendarService _calendarService = CalendarService();

  late final List<Widget> _pages = [
    DashboardScreen(
      onNavigateTab: (index) => setState(() => _index = index),
    ),
    const TasksScreen(),
    const HabitsScreen(),
    CalendarScreen(
      calendarService: _calendarService,
      onEditEntry: _handleEditCalendarEntry,
      onExportEntry: (entry) =>
          CalendarExportService.exportToDeviceCalendar(context, entry),
    ),
    const ExpensesScreen(),
    const ShoppingScreen(),
  ];

  static const _titles = [
    'Today',
    'Tasks',
    'Habits',
    'Calendar',
    'Money',
    'Shopping',
  ];

  @override
  void initState() {
    super.initState();
    NotificationService.init(onTap: _handleNotificationTap);
    pendingNotificationRoute.addListener(_onPendingRoute);
    _onPendingRoute();
    SyncService.refreshPendingCount();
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
        case '/calendar':
          _index = 3;
          break;
        case '/bills':
        case '/expenses':
          _index = 4;
          break;
        case '/shopping':
          _index = 5;
          break;
        default:
          _index = 0;
          break;
      }
    });
  }

  void _handleEditCalendarEntry(CalendarEntry entry) {
    if (!mounted) return;
    switch (entry.type) {
      case CalendarEntryType.task:
      case CalendarEntryType.recurringTask:
        setState(() => _index = 1);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Open task "${entry.title}" (${entry.sourceId}) to edit.'),
          ),
        );
        break;
      case CalendarEntryType.habit:
        setState(() => _index = 2);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Open habit "${entry.title}" to check in or edit.'),
          ),
        );
        break;
      case CalendarEntryType.reminder:
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const NotificationSettingsScreen(),
          ),
        );
        break;
      case CalendarEntryType.event:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Event: ${entry.title}')),
        );
        break;
    }
  }

  Future<void> _openThemeDialog() async {
    final current = appThemeMode.value;
    final picked = await showDialog<ThemeMode>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Theme'),
        children: [
          RadioListTile<ThemeMode>(
            value: ThemeMode.system,
            groupValue: current,
            title: const Text('System'),
            onChanged: (v) => Navigator.pop(ctx, v),
          ),
          RadioListTile<ThemeMode>(
            value: ThemeMode.light,
            groupValue: current,
            title: const Text('Light'),
            onChanged: (v) => Navigator.pop(ctx, v),
          ),
          RadioListTile<ThemeMode>(
            value: ThemeMode.dark,
            groupValue: current,
            title: const Text('Dark'),
            onChanged: (v) => Navigator.pop(ctx, v),
          ),
        ],
      ),
    );
    if (picked != null) {
      await setAppThemeMode(picked);
    }
  }

  Future<void> _onMenuSelected(String value) async {
    if (value == 'sync') {
      await SyncService.syncNow(pullRemote: true);
      return;
    }

    if (value == 'retry_sync') {
      await SyncService.retryFailed();
      return;
    }

    if (value == 'theme') {
      await _openThemeDialog();
      return;
    }

    if (value == 'notifications') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const NotificationSettingsScreen(),
        ),
      );
      return;
    }

    if (value == 'notes') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const NotesScreen()));
      return;
    }

    if (value == 'backup') {
      try {
        await BackupService.shareBackup();
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not export backup: $error')),
          );
        }
      }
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

  Future<void> _openGlobalSearch() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          onSelect: (domain) {
            Navigator.of(context).pop();
            if (domain == 'notes') {
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const NotesScreen()));
              return;
            }
            final index = switch (domain) {
              'tasks' => 1,
              'habits' => 2,
              'expenses' => 4,
              _ => 0,
            };
            if (mounted) setState(() => _index = index);
          },
        ),
      ),
    );
  }

  Widget _buildSyncIndicator(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<SyncStatusSnapshot>(
      valueListenable: SyncService.status,
      builder: (context, snap, _) {
        final hasError = snap.lastError != null && snap.lastError!.isNotEmpty;

        late final String label;
        late final IconData icon;
        late final Color bg;
        late final Color fg;

        if (snap.isSyncing) {
          label = 'Syncing…';
          icon = Icons.sync;
          bg = scheme.secondaryContainer;
          fg = scheme.onSecondaryContainer;
        } else if (!snap.isOnline) {
          label = snap.pendingCount > 0
              ? 'Offline · ${snap.pendingCount} pending'
              : 'Offline';
          icon = Icons.cloud_off;
          bg = scheme.surfaceContainerHighest;
          fg = scheme.onSurfaceVariant;
        } else if (snap.pendingCount > 0 || hasError) {
          label = '${snap.pendingCount} pending';
          icon = hasError ? Icons.error_outline : Icons.cloud_upload_outlined;
          bg = scheme.errorContainer;
          fg = scheme.onErrorContainer;
        } else {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: bg,
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: snap.isSyncing
                      ? null
                      : () => SyncService.syncNow(pullRemote: true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 15, color: fg),
                        const SizedBox(width: 5),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: fg,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!snap.isSyncing && (hasError || snap.pendingCount > 0))
                IconButton(
                  tooltip: 'Retry sync',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => SyncService.retryFailed(),
                  icon: Icon(Icons.refresh, size: 18, color: fg),
                ),
            ],
          ),
        );
      },
    );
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
            Expanded(
              child: Text(
                _titles[_index],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Search',
            onPressed: _openGlobalSearch,
            icon: const Icon(Icons.search),
          ),
          _buildSyncIndicator(context),
          PopupMenuButton<String>(
            tooltip: 'More options',
            onSelected: _onMenuSelected,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'sync',
                child: Row(
                  children: [
                    Icon(Icons.sync, size: 18),
                    SizedBox(width: 8),
                    Text('Sync now'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'retry_sync',
                child: Row(
                  children: [
                    Icon(Icons.refresh, size: 18),
                    SizedBox(width: 8),
                    Text('Retry failed sync'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'theme',
                child: Row(
                  children: [
                    Icon(Icons.brightness_6_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Theme'),
                  ],
                ),
              ),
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
                value: 'notes',
                child: Row(
                  children: [
                    Icon(Icons.sticky_note_2_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Notes'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'backup',
                child: Row(
                  children: [
                    Icon(Icons.backup_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Export backup'),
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
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Calendar',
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
