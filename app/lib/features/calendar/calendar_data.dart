import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../widget/widget_service.dart';
import 'calendar_math.dart';

/// Everyone's events for [from, to), as the viewer may see them.
Future<List<EventView>> fetchEvents(DateTime from, DateTime to) async {
  String q(DateTime d) => Uri.encodeQueryComponent(d.toUtc().toIso8601String());
  final list = await Api.instance.get('/events?from=${q(from)}&to=${q(to)}') as List;
  return list.map((j) => EventView.fromJson(j as Map<String, dynamic>)).toList();
}

/// Me first, then the rest of the crew.
List<User> crew() {
  final s = Session.instance;
  return [if (s.user != null) s.user!, ...s.members.where((m) => m.id != s.user?.id)];
}

/// Events cached by calendar month. Views call [ensure] for the days they
/// show (safe during build: it never notifies synchronously) and read
/// [eventsIn]; completed fetches notify.
class CalendarData extends ChangeNotifier {
  final _months = <int, List<EventView>>{};
  final _loading = <int>{};
  final _errors = <int, Object>{};
  int _generation = 0; // drops results of fetches started before clear()

  static int _key(DateTime d) => d.year * 12 + d.month - 1;
  static DateTime _monthOf(int k) => DateTime(k ~/ 12, k % 12 + 1);

  Iterable<int> _keys(DateTime from, DateTime to) sync* {
    final last = _key(to.subtract(const Duration(microseconds: 1)));
    for (var k = _key(from); k <= last; k++) {
      yield k;
    }
  }

  void ensure(DateTime from, DateTime to) {
    for (final k in _keys(from, to)) {
      if (!_months.containsKey(k) && !_loading.contains(k) && !_errors.containsKey(k)) _fetch(k);
    }
  }

  Future<void> _fetch(int k) async {
    final gen = _generation;
    _loading.add(k);
    try {
      final m = _monthOf(k);
      final events = await fetchEvents(m, DateTime(m.year, m.month + 1));
      if (gen != _generation) return;
      _months[k] = events;
      WidgetService.update(mergeOccurrences(_months.values),
          thisMonthLoaded: _months.containsKey(_key(DateTime.now())));
    } catch (e) {
      if (gen == _generation) _errors[k] = e;
    } finally {
      if (gen == _generation) {
        _loading.remove(k);
        notifyListeners();
      }
    }
  }

  bool loadingIn(DateTime from, DateTime to) => _keys(from, to).any(_loading.contains);
  bool loadedIn(DateTime from, DateTime to) => _keys(from, to).every(_months.containsKey);
  Object? errorIn(DateTime from, DateTime to) {
    for (final k in _keys(from, to)) {
      if (_errors[k] != null) return _errors[k];
    }
    return null;
  }

  /// Every loaded occurrence overlapping [from, to).
  List<EventView> eventsIn(DateTime from, DateTime to) => mergeOccurrences([
        for (final k in _keys(from, to)) ?_months[k],
      ]).where((e) => overlaps(e, from, to)).toList();

  void retry(DateTime from, DateTime to) {
    for (final k in _keys(from, to)) {
      _errors.remove(k);
    }
    ensure(from, to);
    notifyListeners();
  }

  /// Forget everything (after an edit); views re-ensure on rebuild.
  void clear() {
    _generation++;
    _months.clear();
    _loading.clear();
    _errors.clear();
    notifyListeners();
  }

  /// Pull to refresh: refetch the months of [from, to) and wait for them.
  Future<void> refresh(DateTime from, DateTime to) async {
    // Old data stays on screen until the new arrives; a failed refresh keeps it.
    final keys = _keys(from, to).toList();
    for (final k in keys) {
      _errors.remove(k);
    }
    await Future.wait([for (final k in keys) if (!_loading.contains(k)) _fetch(k)]);
  }
}

/// One-line loading note that turns into "Waking the server…" after a few seconds.
class LoadingStrip extends StatefulWidget {
  const LoadingStrip({super.key});
  @override
  State<LoadingStrip> createState() => _LoadingStripState();
}

class _LoadingStripState extends State<LoadingStrip> {
  bool _slow = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 5), () => setState(() => _slow = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Palette.ink)),
          const SizedBox(width: 10),
          Flexible(
            child: Text(_slow ? 'Waking the server… up to a minute.' : 'Loading…',
                style: const TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600)),
          ),
        ]),
      );
}

/// Inline error with a retry, for strips above calendar views.
class ErrorStrip extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const ErrorStrip({super.key, required this.error, required this.onRetry});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        padding: const EdgeInsets.only(left: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Palette.danger, width: 1.5),
        ),
        child: Row(children: [
          Expanded(child: Text('Couldn’t load: $error', maxLines: 2, overflow: TextOverflow.ellipsis)),
          TextButton(
            onPressed: onRetry,
            child: const Text('Try again', style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w700)),
          ),
        ]),
      );
}
