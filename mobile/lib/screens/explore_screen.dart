import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/city_picker.dart';
import '../widgets/common.dart';
import 'crowd_screen.dart';

const categories = [
  'history', 'culture', 'nature', 'food', 'shopping', 'adventure', 'spiritual'
];

/// LocalLens: recommendations for the time and money you have.
class ExploreScreen extends StatelessWidget {
  const ExploreScreen({super.key, required this.api});
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('LocalLens')),
      body: CityPicker(
          api: api, builder: (city) => _Finder(api: api, city: city)),
    );
  }
}

class _Finder extends StatefulWidget {
  const _Finder({required this.api, required this.city});
  final ApiClient api;
  final String city;

  @override
  State<_Finder> createState() => _FinderState();
}

class _FinderState extends State<_Finder> {
  double _hours = 3;
  double _budget = 500;
  int _group = 1;
  bool _rain = false;
  final Set<String> _interests = {};
  TimeOfDay _start = const TimeOfDay(hour: 11, minute: 0);
  List<Map<String, dynamic>>? _results;

  Future<void> _search() async {
    final data = await widget.api.get('/recommendations', {
      'city': widget.city,
      'minutes': '${(_hours * 60).round()}',
      'budget': '${_budget.round()}',
      'start_min': '${_start.hour * 60 + _start.minute}',
      'group': '$_group',
      'interests': _interests.join(','),
      'rain': '$_rain',
    });
    if (mounted) {
      setState(() =>
          _results = (data as List).cast<Map<String, dynamic>>());
    }
  }

  Future<void> _addToTrip(Map<String, dynamic> place) async {
    try {
      final all = ((await widget.api.get('/trips', {'deleted': 'false'})) as List)
          .map((e) => Trip.fromJson(e as Map<String, dynamic>))
          .where((t) => t.city.toLowerCase() == widget.city.toLowerCase())
          .toList();
      if (!mounted) return;
      final startMin = _start.hour * 60 + _start.minute;
      final dur = ((place['minutes'] as int)).clamp(5, 1440 - startMin);
      final newStop = Stop(
        name: '${place['name']}',
        startMin: startMin,
        durationMin: dur,
        indoor: place['indoor'] == 1 || place['indoor'] == true,
      );
      final choice = await showDialog<Trip?>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Add "${place['name']}"'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                FilledButton.icon(
                  onPressed: () => Navigator.pop(dialog, null),
                  icon: const Icon(Icons.add),
                  label: Text('Create new ${widget.city} trip'),
                ),
                if (all.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text('Or add to an existing trip:'),
                ],
                for (final t in all)
                  Card(
                    child: ListTile(
                      title: Text(t.title),
                      subtitle: Text('${t.date} • ${t.stops.length} stops'),
                      onTap: () => Navigator.pop(dialog, t),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(
                  dialog,
                  const Trip(
                      id: -1, title: '', city: '', date: '', stops: [], version: 0)),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
      if (choice != null && choice.id == -1) return;
      if (choice == null) {
        await widget.api.post('/trips', {
          'title': '${widget.city} Trip',
          'city': widget.city,
          'trip_date': isoDate(DateTime.now()),
          'stops': [newStop.toJson()],
        });
        if (mounted) {
          showMessage(context, 'Added "${place['name']}" to new ${widget.city} trip');
        }
      } else {
        await widget.api.put('/trips/${choice.id}', {
          'title': choice.title,
          'city': choice.city,
          'trip_date': choice.date,
          'stops': [...choice.stops.map((s) => s.toJson()), newStop.toJson()],
          'version': choice.version,
        });
        if (mounted) {
          showMessage(context, 'Added "${place['name']}" to ${choice.title}');
        }
      }
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: () => showSafetySheet(context, widget.api, widget.city),
            icon: const Icon(Icons.sos),
            label: Text('Safety & Phrases (${widget.city})'),
          ),
          const SizedBox(height: 8),
          Text('Time available: ${_hours.round()} hours'),
          Slider(
              value: _hours,
              min: 1,
              max: 12,
              divisions: 11,
              onChanged: (v) => setState(() => _hours = v)),
          Text('Total budget: ₹${_budget.round()}'),
          Slider(
              value: _budget,
              max: 5000,
              divisions: 50,
              onChanged: (v) => setState(() => _budget = v)),
          Row(children: [
            Expanded(child: Text('People: $_group')),
            IconButton(
                tooltip: 'Fewer people',
                onPressed: _group > 1 ? () => setState(() => _group--) : null,
                icon: const Icon(Icons.remove_circle_outline)),
            IconButton(
                tooltip: 'More people',
                onPressed: _group < 50 ? () => setState(() => _group++) : null,
                icon: const Icon(Icons.add_circle_outline)),
          ]),
          OutlinedButton.icon(
            icon: const Icon(Icons.schedule),
            label: Text('Start at ${_start.format(context)}'),
            onPressed: () async {
              final t =
                  await showTimePicker(context: context, initialTime: _start);
              if (t != null && mounted) setState(() => _start = t);
            },
          ),
          Wrap(spacing: 8, children: [
            for (final c in categories)
              FilterChip(
                label: Text(c),
                selected: _interests.contains(c),
                onSelected: (on) => setState(() {
                  if (on) {
                    _interests.add(c);
                  } else {
                    _interests.remove(c);
                  }
                }),
              ),
          ]),
          SwitchListTile(
              title: const Text('It is raining'),
              value: _rain,
              onChanged: (v) => setState(() => _rain = v)),
          BusyButton(
              label: 'Find places', icon: Icons.search, onPressed: _search),
          if (results != null && results.isEmpty)
            const Notice('Nothing fits. Try more time, budget or another '
                'start time.'),
          for (final place in results ?? <Map<String, dynamic>>[])
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${place['name']}',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text([
                      ...(place['reasons'] as List),
                      'Open ${hhmm(place['open_min'] as int)} to '
                          '${hhmm(place['close_min'] as int)}',
                      if (place['is_sample'] == 1) 'Sample data, please verify',
                    ].join('\n')),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => _addToTrip(place),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add to Trip'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) => CrowdScreen(
                                      api: widget.api,
                                      placeId: place['id'] as int,
                                      name: '${place['name']}'))),
                          icon: const Icon(Icons.groups, size: 18),
                          label: const Text('Crowd'),
                        ),
                        IconButton(
                          tooltip: 'Map & coordinates',
                          icon: const Icon(Icons.location_on_outlined),
                          onPressed: () => showMapPreview(
                            context,
                            '${place['name']}',
                            widget.city,
                            lat: (place['latitude'] as num?)?.toDouble(),
                            lon: (place['longitude'] as num?)?.toDouble(),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
