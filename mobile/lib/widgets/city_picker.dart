import 'package:flutter/material.dart';

import '../core/api.dart';
import 'common.dart';

/// Loads the supported cities, then builds the screen for the chosen one.
class CityPicker extends StatefulWidget {
  const CityPicker({super.key, required this.api, required this.builder});
  final ApiClient api;
  final Widget Function(String city) builder;

  @override
  State<CityPicker> createState() => _CityPickerState();
}

class _CityPickerState extends State<CityPicker> {
  late Future<List<String>> _cities = _load();
  String? _city;

  Future<List<String>> _load() async =>
      ((await widget.api.get('/cities')) as List).cast<String>();

  void _retry() => setState(() {
        _cities = _load();
      });

  @override
  Widget build(BuildContext context) {
    return AsyncView<List<String>>(
      future: _cities,
      onRetry: _retry,
      builder: (context, cities) {
        if (cities.isEmpty) {
          return Center(
            child: TextButton(
                onPressed: _retry,
                child: const Text('No cities yet. Tap to refresh.')),
          );
        }
        final city = cities.contains(_city) ? _city! : cities.first;
        return Column(children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              for (final c in cities)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(c),
                    selected: c == city,
                    onSelected: (_) => setState(() => _city = c),
                  ),
                ),
              IconButton(
                  tooltip: 'Refresh cities',
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh)),
            ]),
          ),
          Expanded(
              child: KeyedSubtree(
                  key: ValueKey(city), child: widget.builder(city))),
        ]);
      },
    );
  }
}
