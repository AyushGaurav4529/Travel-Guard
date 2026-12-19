import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirm(BuildContext context, String title, String text,
    {String action = 'Confirm'}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(dialog, true), child: Text(action)),
      ],
    ),
  );
  return result ?? false;
}

/// A button that shows progress and cannot be tapped twice.
class BusyButton extends StatefulWidget {
  const BusyButton(
      {super.key, required this.label, required this.onPressed, this.icon});
  final String label;
  final IconData? icon;
  final Future<void> Function()? onPressed;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } catch (error) {
      if (mounted) showMessage(context, '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: _busy || widget.onPressed == null ? null : _run,
      icon: _busy
          ? const SizedBox.square(
              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(widget.icon ?? Icons.check),
      label: Text(widget.label),
    );
  }
}

/// Loading, error with retry, then content.
class AsyncView<T> extends StatelessWidget {
  const AsyncView(
      {super.key,
      required this.future,
      required this.onRetry,
      required this.builder});
  final Future<T> future;
  final VoidCallback onRetry;
  final Widget Function(BuildContext, T) builder;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.cloud_off, size: 48),
                const SizedBox(height: 12),
                Text('${snap.error}', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(
                    onPressed: onRetry, child: const Text('Try again')),
              ]),
            ),
          );
        }
        return builder(context, snap.data as T);
      },
    );
  }
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.icon = Icons.info_outline});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.secondaryContainer,
      child: ListTile(
        leading: Icon(icon, color: colors.onSecondaryContainer),
        title:
            Text(text, style: TextStyle(color: colors.onSecondaryContainer)),
      ),
    );
  }
}

Future<void> showMapPreview(
    BuildContext context, String name, String city,
    {double? lat, double? lon}) async {
  final query = (lat != null && lon != null)
      ? '$lat,$lon'
      : Uri.encodeComponent('$name, $city');
  final url = 'https://www.google.com/maps/search/?api=1&query=$query';
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('City: $city'),
          if (lat != null && lon != null)
            Text('Coordinates: ${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}'),
          const SizedBox(height: 8),
          SelectableText(url, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: url));
            Navigator.pop(dialog);
            showMessage(context, 'Map link copied');
          },
          child: const Text('Copy map link'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

Future<void> showSafetySheet(
    BuildContext context, ApiClient api, String city) async {
  try {
    final data =
        await api.get('/safety', {'city': city}) as Map<String, dynamic>;
    if (!context.mounted) return;
    final emergency = (data['emergency'] as List).cast<Map<String, dynamic>>();
    final phrases = (data['phrases'] as List).cast<Map<String, dynamic>>();
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Safety & Phrases (${data['city']})'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final e in emergency)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${e['label']}'),
                      Text('${e['number']}',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              const Divider(),
              Text('${data['tip']}'),
              const SizedBox(height: 10),
              Text('Useful ${data['language']} phrases',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              for (final p in phrases)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('${p['phrase']} — ${p['meaning']}'),
                ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  } on ApiException catch (error) {
    if (context.mounted) showMessage(context, error.message);
  }
}
