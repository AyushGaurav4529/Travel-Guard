import 'package:flutter/material.dart';

import '../core/api.dart';
import '../widgets/common.dart';
import 'explore_screen.dart' show categories;

class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key, required this.api});
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Price'),
            Tab(text: 'Place'),
            Tab(text: 'Users'),
            Tab(text: 'Log'),
          ]),
        ),
        body: TabBarView(children: [
          _AddForm(
            api: api,
            path: '/admin/prices',
            text: const ['city', 'service', 'unit'],
            numbers: const ['low', 'high'],
          ),
          _AddForm(
            api: api,
            path: '/admin/places',
            text: const ['city', 'name', 'category'],
            numbers: const [
              'cost', 'minutes', 'open_min', 'close_min', 'popularity'
            ],
            hasIndoor: true,
            help: 'Category: ${categories.join(', ')}. Opening and closing are '
                'minutes after midnight (09:00 = 540). Popularity 1 to 5.',
          ),
          _AdminList(api: api, path: '/admin/users', users: true),
          _AdminList(api: api, path: '/admin/audit'),
        ]),
      ),
    );
  }
}

class _AddForm extends StatefulWidget {
  const _AddForm({
    required this.api,
    required this.path,
    required this.text,
    required this.numbers,
    this.hasIndoor = false,
    this.help,
  });
  final ApiClient api;
  final String path;
  final List<String> text;
  final List<String> numbers;
  final bool hasIndoor;
  final String? help;

  @override
  State<_AddForm> createState() => _AddFormState();
}

class _AddFormState extends State<_AddForm> {
  late final Map<String, TextEditingController> _fields = {
    for (final name in [...widget.text, ...widget.numbers])
      name: TextEditingController()
  };
  bool _indoor = false;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final body = <String, dynamic>{
      for (final name in widget.text) name: _fields[name]!.text.trim(),
    };
    for (final name in widget.numbers) {
      final value = int.tryParse(_fields[name]!.text.trim());
      if (value == null) {
        showMessage(context, '$name must be a whole number');
        return;
      }
      body[name] = value;
    }
    if (widget.hasIndoor) body['indoor'] = _indoor;
    await widget.api.post(widget.path, body);
    if (!mounted) return;
    for (final c in _fields.values) {
      c.clear();
    }
    showMessage(context, 'Saved');
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        if (widget.help != null) Notice(widget.help!),
        for (final entry in _fields.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              controller: entry.value,
              keyboardType: widget.numbers.contains(entry.key)
                  ? TextInputType.number
                  : TextInputType.text,
              decoration: InputDecoration(labelText: entry.key),
            ),
          ),
        if (widget.hasIndoor)
          SwitchListTile(
              title: const Text('Indoor'),
              value: _indoor,
              onChanged: (v) => setState(() => _indoor = v)),
        BusyButton(label: 'Add', onPressed: _save),
      ]),
    );
  }
}

class _AdminList extends StatefulWidget {
  const _AdminList(
      {required this.api, required this.path, this.users = false});
  final ApiClient api;
  final String path;
  final bool users;

  @override
  State<_AdminList> createState() => _AdminListState();
}

class _AdminListState extends State<_AdminList> {
  late Future<List<Map<String, dynamic>>> _rows = _load();

  Future<List<Map<String, dynamic>>> _load() async =>
      ((await widget.api.get(widget.path)) as List)
          .cast<Map<String, dynamic>>();

  void _reload() => setState(() {
        _rows = _load();
      });

  Future<void> _setActive(Map<String, dynamic> user, bool active) async {
    final ok = await confirm(context, active ? 'Enable user?' : 'Disable user?',
        '${user['email']} (their data is kept)');
    if (!ok) return;
    try {
      await widget.api
          .post('/admin/users/${user['id']}/active', {'active': active});
      if (mounted) _reload();
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncView<List<Map<String, dynamic>>>(
      future: _rows,
      onRetry: _reload,
      builder: (context, rows) => ListView.builder(
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final row = rows[i];
          if (widget.users) {
            return SwitchListTile(
              title: Text('${row['email']}'),
              subtitle: Text('${row['role']}'),
              value: row['active'] == 1,
              onChanged: (v) => _setActive(row, v),
            );
          }
          return ListTile(
            dense: true,
            title: Text('${row['action']} ${row['detail']}'),
            subtitle: Text('${row['created_at']} • user ${row['user_id']}'),
          );
        },
      ),
    );
  }
}
