import 'package:flutter/material.dart';
import '../services/notification_service.dart';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  final Map<String, bool> _enabled = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    for (final key in NotificationService.channels.keys) {
      _enabled[key] = await NotificationService.isCategoryEnabled(key);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _toggle(String key, bool value) async {
    setState(() => _enabled[key] = value);
    await NotificationService.setCategoryEnabled(key, value);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Notification Preferences')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  ...NotificationService.channels.entries.map((entry) {
                    final key = entry.key;
                    final title = entry.value.$1;
                    final desc = entry.value.$2;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: SwitchListTile(
                        title: Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(desc),
                        value: _enabled[key] ?? true,
                        onChanged: (v) => _toggle(key, v),
                      ),
                    );
                  }),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => NotificationService.showNow(
                      idKey: 'test_notification',
                      categoryKey: 'lifesync_tasks',
                      title: 'LifeSync Test Reminder',
                      body: 'Tap Open to jump straight to Tasks.',
                      route: '/tasks',
                    ),
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('Send test notification'),
                  ),
                ],
              ),
      );
}