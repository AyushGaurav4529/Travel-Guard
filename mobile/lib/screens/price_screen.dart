import 'package:flutter/material.dart';

import '../core/api.dart';
import '../widgets/city_picker.dart';
import '../widgets/common.dart';

/// ScamShield: compare a quoted price with the expected range.
class PriceScreen extends StatelessWidget {
  const PriceScreen({super.key, required this.api});
  final ApiClient api;

  Future<void> _openGuide(BuildContext context) async {
    try {
      final guide = await api.get('/prices/guide') as Map<String, dynamic>;
      if (!context.mounted) return;
      final rates = (guide['rates_to_inr'] as Map).cast<String, num>();
      final tipping = (guide['tipping'] as List).cast<String>();
      var cur = rates.keys.first;
      final amtCtrl = TextEditingController(text: '100');
      await showDialog<void>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, setDlg) {
            final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
            final inr = (amt * (rates[cur] ?? 1)).round();
            return AlertDialog(
              title: const Text('Currency & Tipping Guide'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: amtCtrl,
                            keyboardType: TextInputType.number,
                            decoration:
                                const InputDecoration(labelText: 'Amount'),
                            onChanged: (_) => setDlg(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        DropdownButton<String>(
                          value: cur,
                          items: [
                            for (final k in rates.keys)
                              DropdownMenuItem(value: k, child: Text(k)),
                          ],
                          onChanged: (v) {
                            if (v != null) setDlg(() => cur = v);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text('$amt $cur ≈ ₹$inr',
                        style: Theme.of(context).textTheme.titleLarge),
                    const Divider(),
                    Text('India Tipping Guide',
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 4),
                    for (final t in tipping)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('• $t'),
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
            );
          },
        ),
      );
      amtCtrl.dispose();
    } on ApiException catch (error) {
      if (context.mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ScamShield'),
        actions: [
          IconButton(
            tooltip: 'Currency & Tipping',
            icon: const Icon(Icons.currency_exchange),
            onPressed: () => _openGuide(context),
          ),
        ],
      ),
      body: CityPicker(
          api: api, builder: (city) => _Checker(api: api, city: city)),
    );
  }
}

class _Checker extends StatefulWidget {
  const _Checker({required this.api, required this.city});
  final ApiClient api;
  final String city;

  @override
  State<_Checker> createState() => _CheckerState();
}

class _CheckerState extends State<_Checker> {
  late Future<List<Map<String, dynamic>>> _prices = _load();
  final _quote = TextEditingController();
  final _paid = TextEditingController();
  int? _selected;
  Map<String, dynamic>? _result;

  @override
  void dispose() {
    _quote.dispose();
    _paid.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load() async =>
      ((await widget.api.get('/prices', {'city': widget.city})) as List)
          .cast<Map<String, dynamic>>();

  Future<void> _check() async {
    final amount = int.tryParse(_quote.text.trim());
    if (_selected == null || amount == null || amount <= 0) {
      showMessage(context, 'Choose a service and enter the price in rupees');
      return;
    }
    final data = await widget.api
        .post('/prices/check', {'price_id': _selected, 'quoted': amount});
    if (mounted) setState(() => _result = data as Map<String, dynamic>);
  }

  @override
  Widget build(BuildContext context) {
    return AsyncView<List<Map<String, dynamic>>>(
      future: _prices,
      onRetry: () => setState(() {
        _prices = _load();
      }),
      builder: (context, prices) {
        final result = _result;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (prices.isEmpty) const Notice('No prices for this city yet.'),
              for (final p in prices)
                Card(
                  child: ListTile(
                    selected: _selected == p['id'],
                    leading: Icon(_selected == p['id']
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked),
                    title: Text('${p['service']}'),
                    subtitle: Text(
                        'per ${p['unit']}'
                        '${p['community_avg'] != null ? ' • Community avg ₹${p['community_avg']} (${p['report_count']})' : ''}'),
                    onTap: () => setState(() {
                      _selected = p['id'] as int;
                      _result = null;
                    }),
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _quote,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Price you were quoted', prefixText: '₹ '),
                onChanged: (_) => setState(() => _result = null),
              ),
              const SizedBox(height: 8),
              BusyButton(label: 'Check price', onPressed: _check),
              if (result != null) ...[
                const SizedBox(height: 12),
                Text('Fairness score: ${result['score']}/100',
                    style: Theme.of(context).textTheme.headlineSmall),
                Text('${result['verdict']}',
                    style: Theme.of(context).textTheme.titleMedium),
                Text('Expected: ₹${result['expected_low']} to '
                    '₹${result['expected_high']}'),
                if (result['community_avg'] != null)
                  Text('Community avg paid: ₹${result['community_avg']} '
                      '(${result['report_count']} reports)'),
                Text('How it is scored: ${result['method']}'),
                if (result['is_sample'] == true)
                  const Notice('This range is sample data, not a verified '
                      'market price.'),
                const Text('A high quote is not proof of a scam. Ask what is '
                    'included before deciding.'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _paid,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'What did you pay?', prefixText: '₹ '),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () async {
                        final amt = int.tryParse(_paid.text.trim());
                        if (_selected == null || amt == null || amt <= 0) {
                          showMessage(context, 'Enter the amount you paid');
                          return;
                        }
                        try {
                          final rep = await widget.api.post(
                              '/prices/$_selected/report',
                              {'paid': amt}) as Map<String, dynamic>;
                          _paid.clear();
                          if (!mounted) return;
                          setState(() {
                            _result = {
                              ...?_result,
                              'community_avg': rep['community_avg'],
                              'report_count': rep['report_count'],
                            };
                            _prices = _load();
                          });
                          if (context.mounted) {
                            showMessage(
                                context, 'Thanks! Community price updated.');
                          }
                        } on ApiException catch (e) {
                          if (context.mounted) showMessage(context, e.message);
                        }
                      },
                      child: const Text('Report paid'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
