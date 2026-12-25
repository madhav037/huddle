import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'core/models.dart';
import 'core/theme.dart';
import 'features/calendar/calendar_screen.dart';
import 'features/events/event_editor_screen.dart';
import 'features/events/plans_screen.dart';
import 'features/friends/crew_screen.dart';
import 'features/friends/groups.dart';
import 'features/media/media_strip.dart';
import 'features/memories/memories_screen.dart';
import 'features/notify/popup_service.dart';
import 'features/calendar/holidays.dart';
import 'features/sync/sync_service.dart';
import 'features/update/update_service.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    loadHolidays(); // cached list, refreshed weekly from Google's India holidays
    SyncService.syncIfEnabled(); // background import from the phone's calendars
    PopupService.start(context);
    UpdateService.checkOnStart(context); // quiet; shows a dialog only if a newer release exists
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: const [CalendarScreen(), PlansScreen(), MemoriesScreen(), CrewScreen()],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
          child: Row(children: [
            Expanded(child: Dock(selected: _tab, onSelect: (i) => setState(() => _tab = i))),
            const SizedBox(width: 10),
            AddButton(onPressed: () => showAddSheet(context)),
          ]),
        ),
      ),
    );
  }
}

const _tabs = [
  (Icons.calendar_month_rounded, 'Calendar'),
  (Icons.groups_rounded, 'Plans'),
  (Icons.favorite_border_rounded, 'Memories'),
  (Icons.sentiment_satisfied_alt_rounded, 'Crew'),
];

/// Floating ink pill; the open tab grows into a tomato pill with its name.
class Dock extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  const Dock({super.key, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: Palette.ink, borderRadius: BorderRadius.circular(32)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < _tabs.length; i++)
            _DockTab(icon: _tabs[i].$1, label: _tabs[i].$2, active: i == selected, badge: i == 3, onTap: () => onSelect(i)),
        ],
      ),
    );
  }
}

class _DockTab extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool badge; // Crew shows waiting group invites
  final VoidCallback onTap;
  const _DockTab({required this.icon, required this.label, required this.active, required this.badge, required this.onTap});

  @override
  Widget build(BuildContext context) {
    Widget glyph = Icon(icon, size: 23, color: active ? Colors.white : Palette.paper);
    if (badge) {
      glyph = ValueListenableBuilder<int>(
        valueListenable: pendingInvites,
        builder: (_, n, child) => Badge(
          backgroundColor: Palette.tomato,
          isLabelVisible: n > 0 && !active,
          label: Text('$n'),
          child: child,
        ),
        child: glyph,
      );
    }
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: 48,
          constraints: const BoxConstraints(minWidth: 48),
          padding: EdgeInsets.symmetric(horizontal: active ? 14 : 12),
          decoration: BoxDecoration(
            color: active ? Palette.tomato : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            glyph,
            if (active) ...[
              const SizedBox(width: 7),
              Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Round amber + beside the dock, sticker-style offset shadow.
class AddButton extends StatelessWidget {
  final VoidCallback onPressed;
  const AddButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Add something',
      excludeSemantics: true,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: const [BoxShadow(color: Palette.ink, offset: Offset(3, 3))],
        ),
        child: Material(
          color: const Color(0xFFF2A541),
          shape: const CircleBorder(side: BorderSide(color: Palette.ink, width: 1.5)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: const Icon(Icons.add_rounded, size: 32, color: Palette.ink),
          ),
        ),
      ),
    );
  }
}

/// "Add to Fri 25": Event / Plan / Trip / Photos for the calendar's selected day.
Future<void> showAddSheet(BuildContext context) {
  final day = calendarSelectedDay.value;
  void go(Widget screen) {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Palette.paper,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      side: BorderSide(color: Palette.ink, width: 1.5),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Add to ${DateFormat('EEE d MMM').format(day)}', style: HuddleTheme.display(24)),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.45,
            children: [
              _AddTile(Icons.event_rounded, 'Event', 'Just me, busy or not', Colors.white, Palette.ink,
                  () => go(EventEditorScreen(initialDay: day))),
              _AddTile(Icons.groups_rounded, 'Plan', 'Invite friends, vote on a time', Palette.tomato, Colors.white,
                  () => go(EventEditorScreen(kind: 'plan', initialDay: day))),
              _AddTile(Icons.luggage_rounded, 'Trip', 'Several days, a crew', const Color(0xFF2F6FDE), Colors.white,
                  () => go(EventEditorScreen(kind: 'trip', initialDay: day))),
              _AddTile(Icons.photo_camera_rounded, 'Photos', 'Add to this day', const Color(0xFFF2A541), Palette.ink,
                  () => go(DayPhotosScreen(day: day))),
            ],
          ),
        ]),
      ),
    ),
  );
}

class _AddTile extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final Color bg, fg;
  final VoidCallback onTap;
  const _AddTile(this.icon, this.title, this.sub, this.bg, this.fg, this.onTap);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Palette.ink, offset: Offset(4, 4))],
      ),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Palette.ink, width: 1.5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: fg, size: 28),
              const Spacer(),
              Text(title, style: HuddleTheme.display(18, color: fg)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: fg)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Photos and videos for one day, with the strip's own Add tile.
class DayPhotosScreen extends StatelessWidget {
  final DateTime day;
  const DayPhotosScreen({super.key, required this.day});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(DateFormat('EEE d MMM').format(day), style: HuddleTheme.display(26))),
      body: ListView(padding: const EdgeInsets.symmetric(vertical: 12), children: [MediaStrip(day: dayKey(day))]),
    );
  }
}
