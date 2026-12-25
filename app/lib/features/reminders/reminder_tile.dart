import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'reminder_service.dart';

String reminderLabel(int minutes) => switch (minutes) {
      0 => 'Off',
      1440 => '1 day',
      60 => '1 hour',
      _ => '$minutes min',
    };

/// Profile row: "Remind me before" Off / 10 min / 30 min / 1 hour / 1 day.
class ReminderSettingTile extends StatefulWidget {
  const ReminderSettingTile({super.key});
  @override
  State<ReminderSettingTile> createState() => _ReminderSettingTileState();
}

class _ReminderSettingTileState extends State<ReminderSettingTile> {
  int? _lead;

  @override
  void initState() {
    super.initState();
    ReminderService.lead().then((v) {
      if (mounted) setState(() => _lead = v);
    }, onError: (_) {
      if (mounted) setState(() => _lead = ReminderService.defaultLead);
    });
  }

  Future<void> _pick() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Remind me before', style: HuddleTheme.display(24)),
            const SizedBox(height: 4),
            const Text('For your own events and plans you said yes to.', style: TextStyle(color: Palette.inkSoft)),
            const SizedBox(height: 8),
            RadioGroup<int>(
              groupValue: _lead,
              onChanged: (v) => Navigator.pop(context, v),
              child: Column(children: [
                for (final m in ReminderService.choices)
                  RadioListTile<int>(
                    contentPadding: EdgeInsets.zero,
                    value: m,
                    activeColor: Palette.ink,
                    title: Text(reminderLabel(m)),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
    if (picked == null || picked == _lead || !mounted) return;
    setState(() => _lead = picked);
    await ReminderService.setLead(picked);
  }

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        minTileHeight: 56,
        leading: const Icon(Icons.notifications_none_rounded, color: Palette.ink),
        title: const Text('Remind me before', style: TextStyle(fontSize: 16)),
        trailing: Text(_lead == null ? '' : reminderLabel(_lead!),
            style: const TextStyle(color: Palette.inkSoft, fontSize: 15)),
        onTap: _lead == null ? null : _pick,
      );
}
