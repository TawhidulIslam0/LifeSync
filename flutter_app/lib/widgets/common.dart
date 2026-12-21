import 'package:flutter/material.dart';

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action});
  final String title; final Widget? action;
  @override Widget build(BuildContext context) => Row(children: [Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))), if (action != null) action!]);
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.subtitle});
  final IconData icon; final String title; final String subtitle;
  @override Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 24), child: Column(children: [Icon(icon, size: 42, color: Colors.blueGrey.shade300), const SizedBox(height: 12), Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)), const SizedBox(height: 5), Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: Colors.blueGrey.shade500))]));
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override Widget build(BuildContext context) => const Center(child: CircularProgressIndicator());
}

void showMessage(BuildContext context, String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
