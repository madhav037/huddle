// "Who's free" finder: pure, unit-tested in test/free_finder_test.dart.
import '../../core/models.dart';
import 'calendar_math.dart';

/// Members with no event overlapping [start, end).
List<User> freeMembers(List<User> members, List<EventView> events, DateTime start, DateTime end) {
  final busy = <int>{
    for (final e in events)
      if (overlaps(e, start, end)) ...busyIds(e),
  };
  return members.where((m) => !busy.contains(m.id)).toList();
}
