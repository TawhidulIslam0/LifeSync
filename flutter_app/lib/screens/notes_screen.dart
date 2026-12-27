import 'package:flutter/material.dart';

import '../services/offline_repository.dart';
import '../widgets/common.dart';

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  List<Map<String, dynamic>> _notes = [];
  bool _loading = true;

  Future<void> _load() async {
    try {
      final notes = await OfflineRepository.list('notes', '/notes');
      if (!mounted) return;
      setState(() {
        _notes = List<Map<String, dynamic>>.from(notes)
          ..sort(
            (a, b) => (b['updated_at'] ?? '').toString().compareTo(
              (a['updated_at'] ?? '').toString(),
            ),
          );
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMessage(context, error.toString());
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _id(Map<String, dynamic> note) =>
      (note['_server_id'] ?? note['id'] ?? note['_local_id'] ?? '').toString();

  Future<void> _editNote([Map<String, dynamic>? note]) async {
    final titleController = TextEditingController(
      text: note?['title']?.toString() ?? '',
    );
    final bodyController = TextEditingController(
      text: note?['body']?.toString() ?? '',
    );
    final formKey = GlobalKey<FormState>();
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(note == null ? 'New note' : 'Edit note'),
        content: SizedBox(
          width: 480,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: titleController,
                  autofocus: true,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a title.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: bodyController,
                  maxLength: 8000,
                  minLines: 5,
                  maxLines: 10,
                  decoration: const InputDecoration(
                    labelText: 'Note',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    final title = titleController.text.trim();
    final body = bodyController.text;
    titleController.dispose();
    bodyController.dispose();
    if (save != true || !mounted) return;

    try {
      if (note == null) {
        await OfflineRepository.create(
          domain: 'notes',
          endpoint: '/notes',
          payload: {'title': title, 'body': body},
        );
      } else {
        await OfflineRepository.patch(
          domain: 'notes',
          basePath: '/notes',
          id: _id(note),
          changes: {'title': title, 'body': body},
        );
      }
      await _load();
    } catch (error) {
      if (mounted) showMessage(context, error.toString());
    }
  }

  Future<void> _deleteNote(Map<String, dynamic> note) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text('“${note['title'] ?? 'Untitled'}” will be deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await OfflineRepository.delete(
        domain: 'notes',
        basePath: '/notes',
        id: _id(note),
      );
      await _load();
    } catch (error) {
      if (mounted) showMessage(context, error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notes')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _notes.isEmpty
          ? const Center(child: Text('Your personal notes will appear here.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                itemCount: _notes.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final note = _notes[index];
                  return Card(
                    child: ListTile(
                      title: Text(
                        (note['title'] ?? 'Untitled').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        (note['body'] ?? '').toString(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _editNote(note),
                      trailing: PopupMenuButton<String>(
                        onSelected: (action) {
                          if (action == 'edit') _editNote(note);
                          if (action == 'delete') _deleteNote(note);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _editNote,
        icon: const Icon(Icons.note_add_outlined),
        label: const Text('New note'),
      ),
    );
  }
}
