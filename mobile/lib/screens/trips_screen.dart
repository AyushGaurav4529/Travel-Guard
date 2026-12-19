import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'explore_screen.dart' show categories;
import 'trip_form.dart';
import 'trip_screen.dart';

class TripsScreen extends StatefulWidget {
  const TripsScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  late Future<List<Trip>> _trips;
  bool _bin = false;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _trips = _load();
  }

  Future<List<Trip>> _load() async {
    final bin = _bin;
    dynamic data;
    var offline = false;
    try {
      data = await widget.api.get('/trips', {'deleted': '$bin'});
      if (!bin) {
        await widget.api.store.write('trips_cache', jsonEncode(data));
      }
    } on ApiException catch (error) {
      final cached = (!bin && error.isOffline)
          ? await widget.api.store.read('trips_cache')
          : null;
      if (cached == null) rethrow;
      data = jsonDecode(cached);
      offline = true;
    }
    if (mounted) setState(() => _offline = offline);
    return (data as List)
        .map((e) => Trip.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> _reload() async {
    setState(() {
      _trips = _load();
    });
    try {
      await _trips;
    } catch (_) {
      // AsyncView shows the error.
    }
  }

  Future<void> _create() async {
    await Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => TripForm(api: widget.api)));
    if (mounted) await _reload();
  }

  Future<void> _pickTemplate() async {
    try {
      final list = ((await widget.api.get('/trips/templates')) as List)
          .cast<Map<String, dynamic>>();
      if (!mounted) return;
      final chosen = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Sample trip templates'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final t in list)
                  Card(
                    child: ListTile(
                      title: Text('${t['title']}'),
                      subtitle: Text(
                          '${t['city']} • ${(t['stops'] as List).length} stops'),
                      onTap: () => Navigator.pop(dialog, t),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      if (chosen == null || !mounted) return;
      final created = await widget.api.post('/trips', {
        'title': chosen['title'],
        'city': chosen['city'],
        'trip_date': isoDate(DateTime.now()),
        'stops': chosen['stops'],
      });
      if (!mounted) return;
      final trip = Trip.fromJson(created as Map<String, dynamic>);
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => TripScreen(api: widget.api, trip: trip)),
      );
      if (mounted) await _reload();
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  Future<void> _autoBuild() async {
    try {
      final cities = ((await widget.api.get('/cities')) as List).cast<String>();
      if (cities.isEmpty || !mounted) {
        if (mounted) showMessage(context, 'No cities available yet');
        return;
      }
      var city = cities.first;
      final groupCtrl = TextEditingController();
      final budgetCtrl = TextEditingController(text: '1500');
      var startMin = 540;
      var endMin = 1140;
      var rain = false;
      final interests = <String>{};

      final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, setDlg) => AlertDialog(
            title: const Text('Auto-Build My Day'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: city,
                      decoration: const InputDecoration(labelText: 'City'),
                      items: [
                        for (final c in cities)
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) {
                        if (v != null) setDlg(() => city = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: groupCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Trip group (optional)'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: budgetCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Budget', prefixText: '₹ '),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final t = await showTimePicker(
                                  context: dialog,
                                  initialTime: TimeOfDay(
                                      hour: startMin ~/ 60,
                                      minute: startMin % 60));
                              if (t != null) {
                                setDlg(() => startMin = t.hour * 60 + t.minute);
                              }
                            },
                            child: Text('Start ${hhmm(startMin)}'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final t = await showTimePicker(
                                  context: dialog,
                                  initialTime: TimeOfDay(
                                      hour: endMin ~/ 60, minute: endMin % 60));
                              if (t != null) {
                                setDlg(() => endMin = t.hour * 60 + t.minute);
                              }
                            },
                            child: Text('End ${hhmm(endMin)}'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final c in categories)
                          FilterChip(
                            label: Text(c),
                            selected: interests.contains(c),
                            onSelected: (on) => setDlg(() => on
                                ? interests.add(c)
                                : interests.remove(c)),
                          ),
                      ],
                    ),
                    SwitchListTile(
                      title: const Text('Prefer indoor (rainy day)'),
                      value: rain,
                      onChanged: (v) => setDlg(() => rain = v),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Build Trip')),
            ],
          ),
        ),
      );
      final groupName = groupCtrl.text.trim();
      final budget = int.tryParse(budgetCtrl.text.trim()) ?? 1500;
      groupCtrl.dispose();
      budgetCtrl.dispose();
      if (ok != true || !mounted) return;
      final created = await widget.api.post('/trips/auto-build', {
        'city': city,
        'trip_date': isoDate(DateTime.now()),
        'group_name': groupName,
        'start_min': startMin,
        'end_min': endMin,
        'budget': budget,
        'interests': interests.toList(),
        'rain': rain,
      });
      if (!mounted) return;
      final trip = Trip.fromJson(created as Map<String, dynamic>);
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => TripScreen(api: widget.api, trip: trip)),
      );
      if (mounted) await _reload();
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  Future<void> _restore(Trip trip) async {
    try {
      await widget.api.post('/trips/${trip.id}/restore');
      if (!mounted) return;
      showMessage(context, 'Trip restored');
      await _reload();
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_bin ? 'Bin' : 'My trips'),
        actions: [
          if (!_bin) ...[
            IconButton(
              tooltip: 'Auto-build day',
              icon: const Icon(Icons.auto_fix_high),
              onPressed: _autoBuild,
            ),
            IconButton(
              tooltip: 'Sample templates',
              icon: const Icon(Icons.auto_awesome),
              onPressed: _pickTemplate,
            ),
          ],
          IconButton(
            tooltip: _bin ? 'Back to trips' : 'Open bin',
            icon: Icon(_bin ? Icons.map : Icons.delete_outline),
            onPressed: () {
              _bin = !_bin;
              _reload();
            },
          ),
        ],
      ),
      floatingActionButton: _bin
          ? null
          : FloatingActionButton.extended(
              heroTag: 'newTrip',
              onPressed: _create,
              icon: const Icon(Icons.add),
              label: const Text('New trip'),
            ),
      body: AsyncView<List<Trip>>(
        future: _trips,
        onRetry: _reload,
        builder: (context, trips) => RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              if (_offline)
                const Notice('You are offline. Showing your last saved trips.',
                    icon: Icons.cloud_off),
              if (trips.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    children: [
                      Text(
                          _bin
                              ? 'The bin is empty.'
                              : 'No trips yet. Tap "New trip" or load a sample itinerary.',
                          textAlign: TextAlign.center),
                      if (!_bin) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: _autoBuild,
                              icon: const Icon(Icons.auto_fix_high),
                              label: const Text('Auto-build my day'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _pickTemplate,
                              icon: const Icon(Icons.auto_awesome),
                              label: const Text('Sample templates'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              for (final trip in trips)
                Card(
                  child: ListTile(
                    title: Text(trip.title),
                    subtitle: Text(
                        '${trip.groupName.isNotEmpty ? '[${trip.groupName}] ' : ''}'
                        '${trip.city} • ${trip.date} • '
                        '${trip.stops.length} stops'),
                    trailing: _bin
                        ? TextButton(
                            onPressed: () => _restore(trip),
                            child: const Text('Restore'))
                        : const Icon(Icons.chevron_right),
                    onTap: _bin
                        ? null
                        : () async {
                            await Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                    builder: (_) => TripScreen(
                                        api: widget.api, trip: trip)));
                            if (mounted) await _reload();
                          },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
