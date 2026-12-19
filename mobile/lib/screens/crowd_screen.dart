import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';

/// CrowdSense: estimated crowd by hour plus recent visitor reports.
class CrowdScreen extends StatefulWidget {
  const CrowdScreen(
      {super.key,
      required this.api,
      required this.placeId,
      required this.name});
  final ApiClient api;
  final int placeId;
  final String name;

  @override
  State<CrowdScreen> createState() => _CrowdScreenState();
}

class _CrowdScreenState extends State<CrowdScreen> {
  bool _weekend = false;
  late Future<Map<String, dynamic>> _data = _load();

  String get _path => '/places/${widget.placeId}/crowd';

  DateTime _targetDay() {
    final now = DateTime.now();
    if (!_weekend) return now;
    final diff = (DateTime.saturday - now.weekday + 7) % 7;
    return now.add(Duration(days: diff == 0 ? 7 : diff));
  }

  Future<Map<String, dynamic>> _load() async =>
      (await widget.api.get(_path, {'day': isoDate(_targetDay())}))
          as Map<String, dynamic>;

  void _reload() => setState(() {
        _data = _load();
      });

  Future<void> _report(int level) async {
    try {
      await widget.api.post(_path, {'level': level});
      if (!mounted) return;
      showMessage(context, 'Thank you for the report');
      _reload();
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: AsyncView<Map<String, dynamic>>(
        future: _data,
        onRetry: _reload,
        builder: (context, data) {
          final best = data['best_hour'] as int?;
          final now = data['reported_now'] as Map<String, dynamic>?;
          return ListView(padding: const EdgeInsets.all(12), children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Today')),
                ButtonSegment(value: true, label: Text('This Weekend')),
              ],
              selected: {_weekend},
              onSelectionChanged: (v) {
                _weekend = v.first;
                _reload();
              },
            ),
            const SizedBox(height: 8),
            const Notice('Hourly levels are estimates, not live counts.'),
            if (now != null)
              Notice('Visitors report now: ${now['label']} '
                  '(${now['reports']} reports)'),
            if (best != null)
              Text('Quietest time: ${hhmm(best * 60)}',
                  style: Theme.of(context).textTheme.titleMedium),
            for (final h in (data['hours'] as List).cast<Map>())
              ListTile(
                dense: true,
                leading: Text(hhmm((h['hour'] as int) * 60)),
                title: LinearProgressIndicator(
                    value: (h['level'] as int) / 100, minHeight: 10),
                trailing: Text('${h['label']}'),
              ),
            const Divider(),
            const Text('There now? How crowded is it?'),
            Wrap(spacing: 8, children: [
              for (final entry in const {
                1: 'Empty',
                2: 'Quiet',
                3: 'Moderate',
                4: 'Busy',
                5: 'Packed'
              }.entries)
                ActionChip(
                    label: Text(entry.value),
                    onPressed: () => _report(entry.key)),
            ]),
          ]);
        },
      ),
    );
  }
}
