import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import 'common.dart';

final _usernameRe = RegExp(r'^[a-z0-9_.]{3,20}$');
bool validUsername(String s) => _usernameRe.hasMatch(s);

/// Easy-to-read temporary password (no 0/O/1/l/I).
String generatePassword([Random? rng, int length = 10]) {
  const chars = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = rng ?? Random.secure();
  return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
}

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  late Future<List<User>> _users = _load();

  Future<List<User>> _load() async => (await Api.instance.get('/admin/users') as List)
      .map((j) => User.fromJson(j as Map<String, dynamic>))
      .toList();

  void _reload() => setState(() => _users = _load());

  Future<void> _open([User? u]) async {
    final creds = await showModalBottomSheet<(String, String)?>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PersonSheet(u),
    );
    _reload();
    Session.instance.refreshMembers().ignore();
    if (creds != null && mounted) await _showCredentials(creds.$1, creds.$2);
  }

  Future<void> _showCredentials(String username, String password) {
    final text = 'Huddle login\nUsername: $username\nPassword: $password';
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('Send these to them'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text("You won't see this password again. They can change it in their profile."),
          const SizedBox(height: 16),
          SelectableText('Username: $username\nPassword: $password',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.5)),
        ]),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (c.mounted) toast(c, 'Copied');
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Copy'),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('People')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Palette.ink,
        foregroundColor: Palette.paper,
        onPressed: () => _open(),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Add person'),
      ),
      body: AsyncView(
        future: _users,
        onRetry: _reload,
        builder: (context, List<User> users) => RefreshIndicator(
          color: Palette.ink,
          onRefresh: () async {
            _reload();
            await _users;
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
            children: [
              for (final u in users)
                ListTile(
                  minTileHeight: 64,
                  leading: Opacity(opacity: u.active ? 1 : 0.4, child: Avatar(u)),
                  title: Text(u.displayName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  subtitle: Text([
                    '@${u.username}',
                    if (u.isAdmin) 'admin',
                    if (!u.active) 'deactivated',
                  ].join(' · ')),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _open(u),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Add (user == null) or edit a person. Pops with (username, password) when a
/// password was set, so it can be shown once.
class _PersonSheet extends StatefulWidget {
  final User? user;
  const _PersonSheet(this.user);
  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  User? get u => widget.user;
  bool get _isMe => u != null && u!.id == Session.instance.user?.id;
  late final _username = TextEditingController();
  late final _name = TextEditingController(text: u?.displayName);
  late final _password = TextEditingController(text: u == null ? generatePassword() : '');
  late Color _color = u?.colorValue ?? Palette.friendColors.first;
  late bool _admin = u?.isAdmin ?? false;
  late bool _active = u?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final username = _username.text.trim().toLowerCase();
    final name = _name.text.trim();
    final pw = _password.text.trim();
    if (u == null && !validUsername(username)) {
      return setState(() => _error = 'Username: 3–20 of a–z, 0–9, _ or .');
    }
    if (name.isEmpty) return setState(() => _error = 'Add a display name.');
    if ((u == null || pw.isNotEmpty) && pw.length < 6) return setState(() => _error = 'Password needs 6+ characters.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (u == null) {
        await Api.instance.post('/admin/users', {
          'username': username,
          'display_name': name,
          'password': pw,
          'color': toHex(_color),
          'is_admin': _admin,
        });
      } else {
        await Api.instance.patch('/admin/users/${u!.id}', {
          'display_name': name,
          'color': toHex(_color),
          if (pw.isNotEmpty) 'password': pw,
          if (!_isMe) 'is_admin': _admin,
          if (!_isMe) 'active': _active,
        });
      }
      if (_isMe) await Session.instance.refresh();
      if (!mounted) return;
      Navigator.pop(context, pw.isEmpty ? null : (u?.username ?? username, pw));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(u == null ? 'Add someone' : u!.displayName, style: HuddleTheme.display(26)),
          if (u != null) Text('@${u!.username}', style: const TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 18),
          if (u == null) ...[
            TextField(
              controller: _username,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Username', helperText: 'Lowercase, used to log in'),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Display name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: u == null ? 'Temporary password' : 'Reset password',
              helperText: u == null ? null : 'Leave empty to keep their password',
              suffixIcon: IconButton(
                tooltip: 'Generate a password',
                icon: const Icon(Icons.casino_outlined),
                onPressed: () => setState(() => _password.text = generatePassword()),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text('Colour', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          ColorGrid(selected: _color, onPick: (c) => setState(() => _color = c)),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Admin'),
            subtitle: Text(_isMe ? "You can't remove your own admin" : 'Can add and manage people'),
            value: _admin,
            onChanged: _isMe ? null : (v) => setState(() => _admin = v),
          ),
          if (u != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Active'),
              subtitle: Text(_isMe ? "You can't deactivate yourself" : 'Deactivated people can\'t log in'),
              value: _active,
              onChanged: _isMe ? null : (v) => setState(() => _active = v),
            ),
          const SizedBox(height: 16),
          FormError(_error),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving…' : (u == null ? 'Add to the crew' : 'Save')),
            ),
          ),
        ]),
      ),
    );
  }
}
