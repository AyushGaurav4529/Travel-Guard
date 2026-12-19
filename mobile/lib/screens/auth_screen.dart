import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../widgets/common.dart';

enum AuthMode { signIn, register, reset }

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  AuthMode _mode = AuthMode.signIn;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _showCode(String code) => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => AlertDialog(
          title: const Text('Save your recovery code'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('This is the only way to reset a forgotten password. '
                'It is shown once.'),
            const SizedBox(height: 16),
            SelectableText(code,
                style: Theme.of(context).textTheme.titleMedium),
          ]),
          actions: [
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: code)),
              child: const Text('Copy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('I have saved it'),
            ),
          ],
        ),
      );

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final api = widget.api;
    final email = _email.text.trim();
    switch (_mode) {
      case AuthMode.signIn:
        final data = await api.post(
            '/auth/login', {'email': email, 'password': _password.text});
        await api.adopt(data as Map<String, dynamic>);
      case AuthMode.register:
        final data = await api.post('/auth/register', {
          'name': _name.text.trim(),
          'email': email,
          'password': _password.text,
        }) as Map<String, dynamic>;
        if (!mounted) return;
        await _showCode(data['recovery_code'] as String);
        await api.adopt(data);
      case AuthMode.reset:
        final data = await api.post('/auth/reset-password', {
          'email': email,
          'recovery_code': _code.text.trim(),
          'new_password': _password.text,
        }) as Map<String, dynamic>;
        if (!mounted) return;
        await _showCode(data['recovery_code'] as String);
        if (!mounted) return;
        setState(() => _mode = AuthMode.signIn);
        _password.clear();
        showMessage(context, 'Password changed. Please sign in.');
    }
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    final title = switch (_mode) {
      AuthMode.signIn => 'Sign in',
      AuthMode.register => 'Create account',
      AuthMode.reset => 'Reset password',
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _form,
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(24),
                children: [
                  const Icon(Icons.shield_moon, size: 64),
                  Text('TravelGuard AI',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 24),
                  Text(title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  if (_mode == AuthMode.register) ...[
                    TextFormField(
                      controller: _name,
                      maxLength: 60,
                      decoration: const InputDecoration(labelText: 'Your name'),
                      validator: _required,
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Email'),
                    validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                            .hasMatch((v ?? '').trim())
                        ? null
                        : 'Enter a valid email',
                  ),
                  const SizedBox(height: 16),
                  if (_mode == AuthMode.reset) ...[
                    TextFormField(
                      controller: _code,
                      autocorrect: false,
                      decoration:
                          const InputDecoration(labelText: 'Recovery code'),
                      validator: _required,
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    maxLength: 128,
                    decoration: InputDecoration(
                        labelText: _mode == AuthMode.reset
                            ? 'New password'
                            : 'Password'),
                    validator: (v) {
                      final length = (v ?? '').length;
                      if (length == 0) return 'Required';
                      if (_mode != AuthMode.signIn && length < 10) {
                        return 'Use at least 10 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  BusyButton(
                      key: ValueKey(_mode), label: title, onPressed: _submit),
                  if (_mode != AuthMode.register)
                    TextButton(
                      onPressed: () =>
                          setState(() => _mode = AuthMode.register),
                      child: const Text('New here? Create an account'),
                    ),
                  if (_mode != AuthMode.signIn)
                    TextButton(
                      onPressed: () => setState(() => _mode = AuthMode.signIn),
                      child: const Text('Back to sign in'),
                    ),
                  if (_mode == AuthMode.signIn)
                    TextButton(
                      onPressed: () => setState(() => _mode = AuthMode.reset),
                      child: const Text('Forgot password?'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
