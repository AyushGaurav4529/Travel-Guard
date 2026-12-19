import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';

/// Create or edit a trip and its stops.
class TripForm extends StatefulWidget {
  const TripForm({super.key, required this.api, this.trip});
  final ApiClient api;
  final Trip? trip;

  @override
  State<TripForm> createState() => _TripFormState();
}

class _TripFormState extends State<TripForm> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.trip?.title);
  late final _city = TextEditingController(text: widget.trip?.city);
  late final _group = TextEditingController(text: widget.trip?.groupName);
  late DateTime _date = widget.trip == null
      ? DateTime.now()
      : DateTime.parse(widget.trip!.date);
  late final List<Stop> _stops = [...?widget.trip?.stops];
  bool _dirty = false;

  @override
  void dispose() {
    _title.dispose();
    _city.dispose();
    _group.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _date.isBefore(today) ? _date : today,
      lastDate: DateTime(today.year + 5),
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _dirty = true;
      });
    }
  }

  Future<void> _editStop([int? index]) async {
    final result = await Navigator.push<Stop>(
      context,
      MaterialPageRoute(
          builder: (_) =>
              StopForm(stop: index == null ? null : _stops[index])),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _stops.add(result);
      } else {
        _stops[index] = result;
      }
      _stops.sort((a, b) => a.startMin.compareTo(b.startMin));
      _dirty = true;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final body = <String, dynamic>{
      'title': _title.text.trim(),
      'city': _city.text.trim(),
      'trip_date': isoDate(_date),
      'group_name': _group.text.trim(),
      'stops': _stops.map((s) => s.toJson()).toList(),
    };
    final trip = widget.trip;
    if (trip == null) {
      await widget.api.post('/trips', body);
    } else {
      await widget.api
          .put('/trips/${trip.id}', {...body, 'version': trip.version});
    }
    if (!mounted) return;
    _dirty = false;
    Navigator.pop(context);
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final leave = !_dirty ||
            await confirm(context, 'Discard changes?',
                'Your unsaved changes will be lost.',
                action: 'Discard');
        if (leave && context.mounted) Navigator.pop(context, result);
      },
      child: Scaffold(
        appBar:
            AppBar(title: Text(widget.trip == null ? 'New trip' : 'Edit trip')),
        body: Form(
          key: _form,
          onChanged: () => _dirty = true,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _title,
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Trip name'),
                  validator: _required,
                ),
                TextFormField(
                  controller: _city,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'City'),
                  validator: _required,
                ),
                TextFormField(
                  controller: _group,
                  maxLength: 60,
                  decoration: const InputDecoration(
                      labelText: 'Trip group (optional, for multi-day)'),
                ),
                OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today),
                  label: Text('Date: ${isoDate(_date)}'),
                ),
                const SizedBox(height: 16),
                for (var i = 0; i < _stops.length; i++)
                  Card(
                    child: ListTile(
                      title: Text(_stops[i].name),
                      subtitle: Text(_stops[i].timeRange),
                      onTap: () => _editStop(i),
                      trailing: IconButton(
                        tooltip: 'Remove stop',
                        icon: const Icon(Icons.close),
                        onPressed: () async {
                          final stop = _stops[i];
                          final ok = await confirm(context, 'Remove stop?',
                              'Remove ${stop.name} from this plan?',
                              action: 'Remove');
                          if (ok && mounted) {
                            setState(() {
                              _stops.remove(stop);
                              _dirty = true;
                            });
                          }
                        },
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: _stops.length >= 30 ? null : _editStop,
                  icon: const Icon(Icons.add_location_alt),
                  label: const Text('Add stop'),
                ),
                const SizedBox(height: 8),
                BusyButton(label: 'Save trip', onPressed: _save),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class StopForm extends StatefulWidget {
  const StopForm({super.key, this.stop});
  final Stop? stop;

  @override
  State<StopForm> createState() => _StopFormState();
}

class _StopFormState extends State<StopForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.stop?.name);
  late final _duration =
      TextEditingController(text: '${widget.stop?.durationMin ?? 60}');
  late final _notes = TextEditingController(text: widget.stop?.notes);
  late int _start = widget.stop?.startMin ?? 600;
  late bool _indoor = widget.stop?.indoor ?? false;
  late bool _fixed = widget.stop?.fixed ?? false;

  @override
  void dispose() {
    _name.dispose();
    _duration.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Stop')),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Place or activity'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.schedule),
                label: Text('Starts at ${hhmm(_start)}'),
                onPressed: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime:
                        TimeOfDay(hour: _start ~/ 60, minute: _start % 60),
                  );
                  if (t != null && mounted) {
                    setState(() => _start = t.hour * 60 + t.minute);
                  }
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _duration,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Duration (minutes)'),
                validator: (v) {
                  final n = int.tryParse(v ?? '');
                  if (n == null || n < 5) return 'At least 5 minutes';
                  if (_start + n > 1440) return 'Must end by midnight';
                  return null;
                },
              ),
              SwitchListTile(
                title: const Text('Indoors'),
                value: _indoor,
                onChanged: (v) => setState(() => _indoor = v),
              ),
              SwitchListTile(
                title: const Text('Fixed booking'),
                subtitle: const Text('Never moved automatically'),
                value: _fixed,
                onChanged: (v) => setState(() => _fixed = v),
              ),
              TextFormField(
                controller: _notes,
                maxLength: 200,
                decoration: const InputDecoration(
                    labelText: 'Booking ref / Notes (saved offline)'),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () {
                  if (!_form.currentState!.validate()) return;
                  Navigator.pop(
                    context,
                    Stop(
                      name: _name.text.trim(),
                      startMin: _start,
                      durationMin: int.parse(_duration.text),
                      indoor: _indoor,
                      fixed: _fixed,
                      notes: _notes.text.trim(),
                    ),
                  );
                },
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
