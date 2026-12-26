import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/password_field.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../friends/common.dart';
import '../reminders/reminder_tile.dart';
import '../requests/feature_requests_screen.dart';
import '../sync/sync_settings_tile.dart';
import '../update/update_tile.dart';
import '../update/whats_new_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final User? _me = Session.instance.user;
  late final _name = TextEditingController(text: _me?.displayName);
  late Color _color = _me?.colorValue ?? Palette.friendColors.first;
  late String? _birthday = _me?.birthday;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return toast(context, 'Add a name.');
    setState(() => _saving = true);
    try {
      await Session.instance.updateMe({'display_name': name, 'color': toHex(_color), 'birthday': _birthday});
      if (mounted) toast(context, 'Saved');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_birthday ?? '') ?? DateTime(now.year - 20, now.month, now.day),
      firstDate: DateTime(1920),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.input,
    );
    if (d != null) setState(() => _birthday = dayKey(d));
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Log out?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Log out')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst); // this screen is pushed; leave before home swaps
    await Session.instance.logout();
  }

  @override
  Widget build(BuildContext context) {
    final birthday = DateTime.tryParse(_birthday ?? '');
    return Scaffold(
      appBar: AppBar(title: const Text('You')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          Row(children: [
            Avatar(
              _me == null
                  ? null
                  : User(id: _me.id, username: _me.username, displayName: _name.text, color: toHex(_color)),
              size: 72,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text('@${_me?.username ?? ''}', style: TextStyle(color: Palette.inkSoft, fontSize: 16)),
            ),
          ]),
          const SizedBox(height: 24),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            maxLength: 40,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 8),
          Text('Your colour', style: HuddleTheme.display(20)),
          const SizedBox(height: 12),
          ColorGrid(selected: _color, onPick: (c) => setState(() => _color = c)),
          const SizedBox(height: 24),
          Text('Birthday', style: HuddleTheme.display(20)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickBirthday,
                icon: const Icon(Icons.cake_outlined),
                label: Text(birthday == null ? 'Add your birthday' : DateFormat('d MMMM y').format(birthday)),
              ),
            ),
            if (birthday != null)
              IconButton(
                tooltip: 'Remove birthday',
                onPressed: () => setState(() => _birthday = null),
                icon: const Icon(Icons.close_rounded),
              ),
          ]),
          const SizedBox(height: 24),
          FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save changes')),
          const SizedBox(height: 32),
          const Divider(),
          const SyncSettingsTile(),
          const ReminderSettingTile(),
          const ThemeModeTile(),
          const UpdateCheckTile(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            minTileHeight: 56,
            leading: Icon(Icons.history_rounded, color: Palette.ink),
            title: const Text("What's new", style: TextStyle(fontSize: 16)),
            subtitle: const Text('Every update, and who asked for each feature'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WhatsNewScreen())),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            minTileHeight: 56,
            leading: Icon(Icons.lightbulb_outline_rounded, color: Palette.ink),
            title: const Text('Request a feature', style: TextStyle(fontSize: 16)),
            subtitle: const Text('Tell us what would make ETP better'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FeatureRequestsScreen())),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            minTileHeight: 56,
            leading: Icon(Icons.lock_outline_rounded, color: Palette.ink),
            title: const Text('Change password', style: TextStyle(fontSize: 16)),
            onTap: () => showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              builder: (_) => const _PasswordSheet(),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            minTileHeight: 56,
            leading: const Icon(Icons.logout_rounded, color: Palette.danger),
            title: const Text('Log out', style: TextStyle(fontSize: 16, color: Palette.danger)),
            onTap: _logout,
          ),
        ],
      ),
    );
  }
}

class _PasswordSheet extends StatefulWidget {
  const _PasswordSheet();
  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_next.text.length < 6) return setState(() => _error = 'New password needs 6+ characters.');
    if (_next.text != _again.text) return setState(() => _error = "The new passwords don't match.");
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.instance.post('/me/password', {'current_password': _current.text, 'new_password': _next.text});
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text('Password changed'), behavior: SnackBarBehavior.floating));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Change password', style: HuddleTheme.display(24)),
          const SizedBox(height: 16),
          PasswordField(controller: _current, label: 'Current password', autofocus: true),
          const SizedBox(height: 12),
          PasswordField(controller: _next, label: 'New password'),
          const SizedBox(height: 12),
          PasswordField(controller: _again, label: 'New password again'),
          const SizedBox(height: 20),
          FormError(_error),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Changing…' : 'Change password')),
        ]),
      );
}

/// Light / Dark / System picker; stored on this device only.
class ThemeModeTile extends StatelessWidget {
  const ThemeModeTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeSetting.instance,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.dark_mode_outlined, color: Palette.ink),
            const SizedBox(width: 16),
            const Text('Appearance', style: TextStyle(fontSize: 16)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final (m, label) in [(ThemeMode.system, 'System'), (ThemeMode.light, 'Light'), (ThemeMode.dark, 'Dark')])
              ChoiceChip(
                label: Text(label),
                selected: ThemeSetting.instance.mode == m,
                onSelected: (_) => ThemeSetting.instance.set(m),
              ),
          ]),
        ]),
      ),
    );
  }
}
