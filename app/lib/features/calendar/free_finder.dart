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

/// Who has nothing on between 18:00 and 23:00 on [day].
List<User> freeTonight(List<User> members, List<EventView> events, DateTime day) => freeMembers(
    members, events, DateTime(day.year, day.month, day.day, 18), DateTime(day.year, day.month, day.day, 23));

/// Busy shade 0..3: the more of [total] busy tonight, the darker (a free day stays light).
int busyLevel(int free, int total) => total <= 0 ? 0 : 3 - freeLevel(free, total);

/// Free-o-meter shade 0..3 for [free] of [total]: >=80% 3, >=60% 2, >=40% 1, else 0.
int freeLevel(int free, int total) {
  if (total <= 0) return 0;
  final r = free / total;
  return r >= 0.8 ? 3 : r >= 0.6 ? 2 : r >= 0.4 ? 1 : 0;
}

/// A stretch of [day] when the same people are all free.
class Gap {
  final DateTime start, end;
  final List<User> free;
  const Gap(this.start, this.end, this.free);
}

/// The best window of 2–4 hours between 09:00 and midnight: the most people
/// free for all of it, then the longest, then the one starting nearest 19:00.
/// Null when fewer than two people share any window.
Gap? bestGap(List<User> members, List<EventView> events, DateTime day) {
  DateTime at(int slot) => DateTime(day.year, day.month, day.day, 9, slot * 30); // half-hour slots from 09:00
  const slots = 30, minLen = 4, maxLen = 8; // 09:00–24:00; 2h–4h
  final evening = DateTime(day.year, day.month, day.day, 19);
  Gap? best;
  int score(Gap g) => g.start.difference(evening).inMinutes.abs();
  for (var s = 0; s + minLen <= slots; s++) {
    for (var e = s + minLen; e <= slots && e - s <= maxLen; e++) {
      final free = freeMembers(members, events, at(s), at(e));
      if (free.length < 2) break; // a longer window only loses people
      final g = Gap(at(s), at(e), free);
      if (best == null) {
        best = g;
        continue;
      }
      final b = best;
      final len = g.end.difference(g.start), bLen = b.end.difference(b.start);
      if (free.length > b.free.length ||
          free.length == b.free.length && (len > bLen || len == bLen && score(g) < score(b))) {
        best = g;
      }
    }
  }
  return best;
}
