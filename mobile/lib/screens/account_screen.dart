import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../widgets/common.dart';
import 'admin_screen.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  late Future<Map<String, dynamic>> _me = _load();

  Future<Map<String, dynamic>> _load() async =>
      (await widget.api.get('/auth/me')) as Map<String, dynamic>;

  Future<void> _export() async {
    try {
      final data = await widget.api.get('/auth/export');
      if (!mounted) return;
      final text = const JsonEncoder.withIndent('  ').convert(data);
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('My data'), actions: [
              IconButton(
                  tooltip: 'Copy',
                  icon: const Icon(Icons.copy),
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: text))),
            ]),
            body: SingleChildScrollView(
                padding: const EdgeInsets.all(12), child: SelectableText(text)),
          ),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  Future<void> _deleteAccount() async {
    var password = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete account permanently?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Your account and trips will be erased. This cannot be '
              'undone. Enter your password to confirm.'),
          const SizedBox(height: 12),
          TextField(
            obscureText: true,
            onChanged: (v) => password = v,
            decoration: const InputDecoration(labelText: 'Password'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete forever')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.api.post('/auth/delete-account', {'password': password});
      await widget.api.clearSession();
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(children: [
        FutureBuilder<Map<String, dynamic>>(
          future: _me,
          builder: (context, snap) {
            final me = snap.data;
            if (me == null) {
              return ListTile(
                title: Text(snap.hasError ? '${snap.error}' : 'Loading...'),
                onTap: () => setState(() {
                  _me = _load();
                }),
              );
            }
            return Column(children: [
              ListTile(
                  leading: const Icon(Icons.person),
                  title: Text('${me['name']}'),
                  subtitle: Text('${me['email']}')),
              if (me['role'] == 'admin')
                ListTile(
                  leading: const Icon(Icons.admin_panel_settings),
                  title: const Text('Admin'),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                          builder: (_) => AdminScreen(api: widget.api))),
                ),
            ]);
          },
        ),
        ListTile(
            leading: const Icon(Icons.download),
            title: const Text('Export my data'),
            onTap: _export),
        ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: widget.api.logout),
        ListTile(
            leading: const Icon(Icons.delete_forever),
            title: const Text('Delete my account'),
            onTap: _deleteAccount),
      ]),
    );
  }
}
