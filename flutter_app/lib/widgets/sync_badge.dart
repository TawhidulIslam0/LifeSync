import 'package:flutter/material.dart';

class SyncRecordBadge extends StatelessWidget {
  const SyncRecordBadge({super.key, required this.status});

  final String? status;

  @override
  Widget build(BuildContext context) {
    if (status == null || status == 'synced') {
      return const SizedBox.shrink();
    }
    final isConflict = status == 'conflict';
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Icon(
        isConflict ? Icons.warning_amber_rounded : Icons.cloud_upload_outlined,
        size: 16,
        color: isConflict ? scheme.error : scheme.tertiary,
      ),
    );
  }
}