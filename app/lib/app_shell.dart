import 'package:flutter/material.dart';

import 'features/calendar/calendar_screen.dart';
import 'features/events/plans_screen.dart';
import 'core/theme.dart';
import 'features/friends/crew_screen.dart';
import 'features/friends/groups.dart';
import 'features/memories/memories_screen.dart';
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
    SyncService.syncIfEnabled(); // background import from the phone's calendars
    UpdateService.checkOnStart(context); // quiet; shows a dialog only if a newer release exists
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: const [CalendarScreen(), PlansScreen(), MemoriesScreen(), CrewScreen()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.calendar_view_month_rounded), label: 'Calendar'),
          NavigationDestination(icon: Icon(Icons.local_activity_rounded), label: 'Plans'),
          NavigationDestination(icon: Icon(Icons.auto_stories_rounded), label: 'Memories'),
          NavigationDestination(icon: _CrewIcon(), label: 'Crew'),
        ],
      ),
    );
  }
}

/// Crew tab icon with a dot when group invites are waiting.
class _CrewIcon extends StatelessWidget {
  const _CrewIcon();
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: pendingInvites,
        builder: (_, n, icon) => Badge(
          backgroundColor: Palette.tomato,
          isLabelVisible: n > 0,
          label: Text('$n'),
          child: icon,
        ),
        child: const Icon(Icons.groups_rounded),
      );
}
