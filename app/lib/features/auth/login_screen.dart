import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _slow = false; // server is probably waking up
  String? _error;
  Timer? _slowTimer;

  @override
  void dispose() {
    _slowTimer?.cancel();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your username and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _slowTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _slow = true);
    });
    try {
      await Session.instance.login(_username.text, _password.text);
      // HuddleApp swaps to the app shell when the session has a user.
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is ApiException && e.status == 401 ? 'That username and password don’t match.' : '$e');
      }
    } finally {
      _slowTimer?.cancel();
      if (mounted) {
        setState(() {
          _busy = false;
          _slow = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Image.asset('assets/logo.png', height: 150, alignment: Alignment.centerLeft),
                  const SizedBox(height: 8),
                  Text('ETP', style: HuddleTheme.display(76)),
                  const SizedBox(height: 10),
                  const Text('Exam time pass. The crew’s calendar.', style: TextStyle(fontSize: 18, color: Palette.inkSoft)),
                  const SizedBox(height: 40),
                  TextField(
                    controller: _username,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.username],
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'Username'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _busy ? null : _login(),
                    decoration: const InputDecoration(labelText: 'Password'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Palette.danger, fontWeight: FontWeight.w600)),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _login,
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Palette.paper))
                        : const Text('Log in'),
                  ),
                  if (_slow) ...[
                    const SizedBox(height: 14),
                    const Text('Waking the server… it naps when nobody’s around. Up to a minute.',
                        textAlign: TextAlign.center, style: TextStyle(color: Palette.inkSoft)),
                  ],
                  const SizedBox(height: 28),
                  const Text('Ask your admin for an account.',
                      textAlign: TextAlign.center, style: TextStyle(color: Palette.inkSoft)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
