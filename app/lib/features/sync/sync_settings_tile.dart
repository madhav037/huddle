import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import 'sync_service.dart';

/// Shown on the profile screen: turn phone calendar import on/off, pick
/// calendars, choose default visibility, "sync now".
class SyncSettingsTile extends StatefulWidget {
  const SyncSettingsTile({super.key});
  @override
  State<SyncSettingsTile> createState() => _SyncSettingsTileState();
}

class _SyncSettingsTileState extends State<SyncSettingsTile> {
  bool _loaded = false;
  bool _enabled = false;
  List<String> _ids = const [];
  DateTime? _last;
  bool _syncing = false;
  bool _savingVisibility = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final enabled = await SyncService.isEnabled();
      final ids = await SyncService.calendarIds();
      final last = await SyncService.lastSync();
      if (!mounted) return;
      setState(() {
        _enabled = enabled;
        _ids = ids;
        _last = last;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true); // no prefs (e.g. tests): show defaults
    }
  }

  Future<void> _toggle(bool on) async {
    setState(() => _error = null);
    if (on && !await _safe(SyncService.requestAccess)) {
      setState(() => _error = const SyncDenied().toString());
      return;
    }
    await SyncService.setEnabled(on);
    setState(() => _enabled = on);
    if (on && _ids.isEmpty) await _pickCalendars();
  }

  Future<bool> _safe(Future<bool> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return false;
    }
  }

  Future<void> _pickCalendars() async {
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CalendarPicker(initial: _ids.toSet()),
    );
    if (picked == null || !mounted) return;
    await SyncService.setCalendarIds(picked);
    setState(() => _ids = picked);
    await _syncNow();
  }

  Future<void> _syncNow() async {
    setState(() {
      _syncing = true;
      _error = null;
    });
    try {
      final at = await SyncService.syncNow();
      if (mounted) setState(() => _last = at);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException || e is SyncDenied ? e.toString() : "Couldn't read your calendars. Try again.");
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _setVisibility(String v) async {
    setState(() {
      _savingVisibility = true;
      _error = null;
    });
    try {
      await Session.instance.updateMe({'sync_visibility': v});
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _savingVisibility = false);
    }
  }

  String get _lastText {
    final l = _last;
    if (l == null) return 'Not synced yet';
    final now = DateTime.now();
    final sameDay = dayKey(l) == dayKey(now);
    return 'Last synced ${sameDay ? 'today' : DateFormat('d MMM').format(l)} at ${DateFormat.Hm().format(l)}';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Palette.ink, width: 1.5),
        borderRadius: BorderRadius.circular(18),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _enabled,
            onChanged: _loaded ? _toggle : null,
            activeThumbColor: Palette.paper,
            activeTrackColor: Palette.ink,
            title: Text('Import phone calendars', style: HuddleTheme.display(19, weight: FontWeight.w700)),
            subtitle: Text('Google, Samsung or Apple calendars on this phone', style: text.bodyMedium?.copyWith(color: Palette.inkSoft)),
          ),
          if (_enabled) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: 48,
              title: const Text('Calendars', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(_ids.isEmpty ? 'None picked yet' : '${_ids.length} picked'),
              trailing: const Icon(Icons.chevron_right_rounded, semanticLabel: 'Pick calendars'),
              onTap: _pickCalendars,
            ),
            const SizedBox(height: 8),
            Text('Default for imported events', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ListenableBuilder(
                listenable: Session.instance,
                builder: (context, _) => SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: Palette.ink,
                    selectedForegroundColor: Palette.paper,
                    foregroundColor: Palette.ink,
                    side: const BorderSide(color: Palette.ink, width: 1.5),
                    minimumSize: const Size(48, 48),
                  ),
                  segments: const [
                    ButtonSegment(value: 'private', label: Text('Busy only (recommended)')),
                    ButtonSegment(value: 'everyone', label: Text('Everyone sees details')),
                  ],
                  selected: {Session.instance.user?.syncVisibility ?? 'private'},
                  onSelectionChanged: _savingVisibility ? null : (s) => _setVisibility(s.first),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text('Applies to newly imported events. You can change any event later.',
                style: text.bodySmall?.copyWith(color: Palette.inkSoft)),
            const SizedBox(height: 14),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _syncing ? null : _syncNow,
                  icon: _syncing
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Palette.ink))
                      : const Icon(Icons.sync_rounded),
                  label: Text(_syncing ? 'Syncing…' : 'Sync now'),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(_lastText, style: text.bodySmall?.copyWith(color: Palette.inkSoft))),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(_error!, style: text.bodyMedium?.copyWith(color: Palette.danger)),
            ),
          ],
        ],
      ),
    );
  }
}

class _CalendarPicker extends StatefulWidget {
  final Set<String> initial;
  const _CalendarPicker({required this.initial});
  @override
  State<_CalendarPicker> createState() => _CalendarPickerState();
}

class _CalendarPickerState extends State<_CalendarPicker> {
  late final Set<String> _picked = {...widget.initial};
  late Future<List<Calendar>> _calendars = SyncService.phoneCalendars();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Which calendars?', style: HuddleTheme.display(24)),
              const SizedBox(height: 4),
              const Text('Pick the ones your crew should know about.', style: TextStyle(color: Palette.inkSoft)),
              const SizedBox(height: 12),
              Flexible(
                child: FutureBuilder<List<Calendar>>(
                  future: _calendars,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator(color: Palette.ink)),
                      );
                    }
                    if (snap.hasError) {
                      return Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(snap.error is SyncDenied ? snap.error.toString() : "Couldn't read your calendars."),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: () => setState(() => _calendars = SyncService.phoneCalendars()),
                          child: const Text('Try again'),
                        ),
                      ]);
                    }
                    final cals = snap.data!;
                    if (cals.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('No calendars on this phone yet. Add your Google account in phone Settings first.'),
                      );
                    }
                    return ListView(
                      shrinkWrap: true,
                      children: [
                        for (final c in cals)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _picked.contains(c.id),
                            activeColor: Palette.ink,
                            onChanged: (v) => setState(() => v == true ? _picked.add(c.id) : _picked.remove(c.id)),
                            secondary: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(color: c.color ?? Palette.busy, shape: BoxShape.circle),
                            ),
                            title: Text(c.name),
                            subtitle: c.accountName == null ? null : Text(c.accountName!),
                          ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.pop(context, _picked.toList()),
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
