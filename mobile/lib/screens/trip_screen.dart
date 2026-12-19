import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'trip_form.dart';

/// Itinerary view with TripShield re-planning.
class TripScreen extends StatefulWidget {
  const TripScreen({super.key, required this.api, required this.trip});
  final ApiClient api;
  final Trip trip;

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  late Trip _trip = widget.trip;
  int? _rain;
  List<Map<String, dynamic>> _places = [];
  List<Map<String, dynamic>> _expenses = [];

  String get _path => '/trips/${_trip.id}';

  @override
  void initState() {
    super.initState();
    _checkWeather();
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    try {
      final results = await Future.wait([
        widget.api.get('/places', {'city': _trip.city}),
        widget.api.get('$_path/expenses'),
      ]);
      if (!mounted) return;
      setState(() {
        _places = (results[0] as List).cast<Map<String, dynamic>>();
        _expenses = (results[1] as List).cast<Map<String, dynamic>>();
      });
    } on ApiException {
      // Optional metadata.
    }
  }

  int get _estEntryFees {
    var total = 0;
    for (final s in _trip.stops) {
      for (final p in _places) {
        if ('${p['name']}'.toLowerCase() == s.name.toLowerCase()) {
          total += p['cost'] as int;
          break;
        }
      }
    }
    return total;
  }

  int get _loggedTotal =>
      _expenses.fold(0, (acc, e) => acc + (e['amount'] as int));

  Map<String, dynamic>? _matchPlace(String name) {
    for (final p in _places) {
      if ('${p['name']}'.toLowerCase() == name.toLowerCase()) return p;
    }
    return null;
  }

  Future<void> _checkWeather() async {
    try {
      final data = await widget.api.get('$_path/weather') as Map;
      if (mounted && data['rain_likely'] == true) {
        setState(() => _rain = data['rain_chance'] as int);
      }
    } on ApiException {
      // Weather is optional.
    }
  }

  Future<void> _reload() async {
    final data = await widget.api.get(_path);
    if (mounted) {
      setState(() => _trip = Trip.fromJson(data as Map<String, dynamic>));
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  Future<void> _disrupt(int index) async {
    final choice = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(children: [
            ListTile(title: Text('What happened at ${_trip.stops[index].name}?')),
            for (final minutes in [30, 60, 120, 180])
              ListTile(
                leading: const Icon(Icons.timer),
                title: Text('Running $minutes minutes late'),
                onTap: () => Navigator.pop(
                    sheet, {'kind': 'delay', 'delay_min': minutes}),
              ),
            ListTile(
              leading: const Icon(Icons.block),
              title: const Text('It is closed'),
              onTap: () => Navigator.pop(sheet, {'kind': 'closure'}),
            ),
            ListTile(
              leading: const Icon(Icons.umbrella),
              title: const Text('Bad weather from here on'),
              onTap: () => Navigator.pop(sheet, {'kind': 'weather'}),
            ),
          ]),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    await _guard(() async {
      final plan = await widget.api.post(
              '$_path/replan', {...choice, 'stop_index': index})
          as Map<String, dynamic>;
      if (!mounted) return;
      final stops = stopsFrom(plan['stops']);
      final accept = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Suggested new plan'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final change in plan['changes'] as List) Text('• $change'),
                for (final warning in plan['warnings'] as List)
                  Text('⚠ $warning'),
                const Divider(),
                for (final s in stops) Text('${s.timeRange}  ${s.name}'),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Keep my plan')),
            FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Use new plan')),
          ],
        ),
      );
      if (accept != true) return;
      await widget.api.post('$_path/apply', {
        'version': plan['version'],
        'stops': plan['stops'],
        'reason': 'Disruption: ${choice['kind']}',
      });
      await _reload();
      if (mounted) showMessage(context, 'Plan updated. You can undo it.');
    });
  }

  Future<void> _menu(String action) => _guard(() async {
        switch (action) {
          case 'edit':
            await _reload();
            if (!mounted) return;
            await Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => TripForm(api: widget.api, trip: _trip)));
            if (mounted) await _reload();
          case 'undo':
            await widget.api.post('$_path/undo');
            await _reload();
            if (mounted) showMessage(context, 'Previous plan restored');
          case 'share':
            await _shareSummary();
          case 'delete':
            final ok = await confirm(context, 'Move to bin?',
                'You can restore this trip from the bin at any time.',
                action: 'Move to bin');
            if (!ok) return;
            await widget.api.delete(_path);
            if (mounted) Navigator.pop(context);
        }
      });

  Future<void> _shareSummary() async {
    final lines = [
      'TravelGuard AI — ${_trip.title}',
      '${_trip.city} • ${_trip.date}'
          '${_trip.groupName.isNotEmpty ? ' (${_trip.groupName})' : ''}',
      'Est. Entry Fees: ₹$_estEntryFees | Logged Spend: ₹$_loggedTotal',
      '',
      for (final s in _trip.stops)
        '• ${s.timeRange}  ${s.name} (${s.indoor ? 'Indoor' : 'Outdoor'}${s.fixed ? ', Fixed' : ''})'
            '${s.notes.isNotEmpty ? ' — Note: ${s.notes}' : ''}',
    ];
    final text = lines.join('\n');
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Shareable Trip Summary'),
        content: SingleChildScrollView(child: SelectableText(text)),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              Navigator.pop(dialog);
              showMessage(context, 'Summary copied');
            },
            child: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openBudget() async {
    final titleCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    var category = 'transport';
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDlg) => AlertDialog(
          title: const Text('Trip Budget & Expenses'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Est. Entry Fees'),
                                Text('₹$_estEntryFees',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Logged Spend'),
                                Text('₹$_loggedTotal',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: titleCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Expense (e.g. Auto)'),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: amtCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Amount', prefixText: '₹ '),
                        ),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<String>(
                        value: category,
                        items: const [
                          DropdownMenuItem(
                              value: 'transport', child: Text('Transport')),
                          DropdownMenuItem(value: 'food', child: Text('Food')),
                          DropdownMenuItem(
                              value: 'tickets', child: Text('Tickets')),
                          DropdownMenuItem(
                              value: 'shopping', child: Text('Shopping')),
                          DropdownMenuItem(
                              value: 'other', child: Text('Other')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDlg(() => category = v);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: () async {
                      final t = titleCtrl.text.trim();
                      final amt = int.tryParse(amtCtrl.text.trim());
                      if (t.isEmpty || amt == null || amt <= 0) {
                        showMessage(context, 'Enter title and amount');
                        return;
                      }
                      try {
                        final added = await widget.api.post('$_path/expenses', {
                          'title': t,
                          'category': category,
                          'amount': amt,
                        }) as Map<String, dynamic>;
                        titleCtrl.clear();
                        amtCtrl.clear();
                        setState(() => _expenses.insert(0, added));
                        setDlg(() {});
                      } on ApiException catch (e) {
                        if (mounted) showMessage(context, e.message);
                      }
                    },
                    child: const Text('Add Expense'),
                  ),
                  const SizedBox(height: 8),
                  if (_expenses.isEmpty)
                    const Text('No expenses logged yet.')
                  else
                    for (final e in _expenses)
                      ListTile(
                        dense: true,
                        title: Text('${e['title']}'),
                        subtitle: Text('${e['category']} • ₹${e['amount']}'),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            try {
                              await widget.api
                                  .delete('$_path/expenses/${e['id']}');
                              setState(() => _expenses
                                  .removeWhere((x) => x['id'] == e['id']));
                              setDlg(() {});
                            } on ApiException catch (err) {
                              if (mounted) showMessage(context, err.message);
                            }
                          },
                        ),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    amtCtrl.dispose();
  }

  Future<void> _openChecklist() async {
    List<Map<String, dynamic>> items;
    try {
      items = ((await widget.api.get('$_path/checklist',
              {'rain_likely': '${_rain != null}'})) as List)
          .cast<Map<String, dynamic>>();
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
      return;
    }
    if (!mounted) return;
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDlg) => AlertDialog(
          title: const Text('Smart Packing Checklist'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: ctrl,
                          decoration:
                              const InputDecoration(labelText: 'Add item'),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_circle),
                        onPressed: () async {
                          final txt = ctrl.text.trim();
                          if (txt.isEmpty) return;
                          try {
                            final added = await widget.api.post(
                                '$_path/checklist', {'item': txt})
                                as Map<String, dynamic>;
                            ctrl.clear();
                            setDlg(() => items.add(added));
                          } on ApiException catch (e) {
                            if (mounted) showMessage(context, e.message);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < items.length; i++)
                    CheckboxListTile(
                      dense: true,
                      value: items[i]['done'] == 1,
                      title: Text('${items[i]['item']}',
                          style: TextStyle(
                              decoration: items[i]['done'] == 1
                                  ? TextDecoration.lineThrough
                                  : null)),
                      onChanged: (_) async {
                        try {
                          final upd = await widget.api.post(
                                  '$_path/checklist/${items[i]['id']}/toggle')
                              as Map<String, dynamic>;
                          setDlg(() => items[i] = upd);
                        } on ApiException catch (e) {
                          if (mounted) showMessage(context, e.message);
                        }
                      },
                      secondary: IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () async {
                          try {
                            await widget.api.delete(
                                '$_path/checklist/${items[i]['id']}');
                            setDlg(() => items.removeAt(i));
                          } on ApiException catch (e) {
                            if (mounted) showMessage(context, e.message);
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalCost = _estEntryFees + _loggedTotal;
    return Scaffold(
      appBar: AppBar(
        title: Text(_trip.title),
        actions: [
          PopupMenuButton<String>(
            onSelected: _menu,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'undo', child: Text('Undo last change')),
              PopupMenuItem(value: 'share', child: Text('Share summary')),
              PopupMenuItem(value: 'delete', child: Text('Move to bin')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(
              '${_trip.city} • ${_trip.date}'
              '${_trip.groupName.isNotEmpty ? ' • ${_trip.groupName}' : ''}',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.account_balance_wallet, size: 18),
                label: Text('Budget ₹$totalCost'),
                onPressed: _openBudget,
              ),
              ActionChip(
                avatar: const Icon(Icons.checklist, size: 18),
                label: const Text('Checklist'),
                onPressed: _openChecklist,
              ),
              ActionChip(
                avatar: const Icon(Icons.sos, size: 18),
                label: const Text('Safety & Phrases'),
                onPressed: () =>
                    showSafetySheet(context, widget.api, _trip.city),
              ),
              ActionChip(
                avatar: const Icon(Icons.share, size: 18),
                label: const Text('Share'),
                onPressed: _shareSummary,
              ),
            ],
          ),
          if (_rain != null)
            Notice(
                'Rain is likely ($_rain%). Tap a stop and choose bad weather '
                'to see indoor options.',
                icon: Icons.umbrella),
          if (_trip.stops.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text('No stops yet. Use Edit to add some.',
                  textAlign: TextAlign.center),
            )
          else
            const Notice('Something changed? Tap any stop to replan.'),
          for (var i = 0; i < _trip.stops.length; i++) ...[
            Builder(builder: (context) {
              final s = _trip.stops[i];
              final place = _matchPlace(s.name);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    children: [
                      const SizedBox(height: 18),
                      Icon(Icons.circle,
                          size: 12,
                          color: Theme.of(context).colorScheme.primary),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Card(
                      child: ListTile(
                        leading: Icon(s.fixed
                            ? Icons.lock
                            : s.indoor
                                ? Icons.museum
                                : Icons.park),
                        title: Text(s.name),
                        subtitle: Text(
                            '${s.timeRange} (${s.durationMin} min)\n'
                            '${s.indoor ? 'Indoor' : 'Outdoor'}'
                            '${s.fixed ? ' • Fixed' : ''}'
                            '${s.notes.isNotEmpty ? '\nNote: ${s.notes}' : ''}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Map & coordinates',
                              icon: const Icon(Icons.location_on_outlined),
                              onPressed: () => showMapPreview(
                                context,
                                s.name,
                                _trip.city,
                                lat: (place?['latitude'] as num?)?.toDouble(),
                                lon: (place?['longitude'] as num?)?.toDouble(),
                              ),
                            ),
                            const Icon(Icons.warning_amber),
                          ],
                        ),
                        onTap: () => _disrupt(i),
                      ),
                    ),
                  ),
                ],
              );
            }),
            if (i < _trip.stops.length - 1)
              Builder(builder: (context) {
                final gap = _trip.stops[i + 1].startMin -
                    (_trip.stops[i].startMin + _trip.stops[i].durationMin);
                if (gap <= 0) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(left: 28, top: 2, bottom: 2),
                  child: Text('↓ $gap min buffer / travel',
                      style: Theme.of(context).textTheme.bodySmall),
                );
              }),
          ],
        ],
      ),
    );
  }
}
