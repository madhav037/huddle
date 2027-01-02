import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../bets/bet_screen.dart';
import '../bets/done_card.dart';
import '../events/event_detail_screen.dart';
import '../friends/common.dart';
import '../media/media_thumb.dart';
import '../media/media_viewer.dart';
import '../widget/widget_service.dart';

/// "1 year ago", "3 months ago", "Last week"… for a past day relative to [now].
String agoLabel(String day, DateTime now) {
  final d = DateTime.parse(day);
  final months = (now.year - d.year) * 12 + now.month - d.month - (now.day < d.day ? 1 : 0);
  if (months >= 12) {
    final y = months ~/ 12;
    return y == 1 ? '1 year ago' : '$y years ago';
  }
  if (months >= 1) return months == 1 ? '1 month ago' : '$months months ago';
  final days = DateTime(now.year, now.month, now.day).difference(d).inDays;
  if (days <= 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  return days < 14 ? 'Last week' : '${days ~/ 7} weeks ago';
}

class MemoriesScreen extends StatefulWidget {
  const MemoriesScreen({super.key});
  @override
  State<MemoriesScreen> createState() => _MemoriesScreenState();
}

class _MemoriesScreenState extends State<MemoriesScreen> {
  List<Memory> _onThisDay = [];
  List<Memory> _timeline = [];
  String? _nextBefore;
  bool _loading = false;
  bool _loaded = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    _nextBefore = null;
    await _fetch(first: true);
  }

  Future<void> _fetch({bool first = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = first || _nextBefore == null ? '' : '&before=$_nextBefore';
      final res = await Api.instance.get('/memories?limit=20$q') as Map<String, dynamic>;
      List<Memory> parse(dynamic l) =>
          (l as List? ?? []).map((m) => Memory.fromJson(m as Map<String, dynamic>)).toList();
      if (!mounted) return;
      setState(() {
        if (first) {
          _onThisDay = parse(res['on_this_day']); // only the first page carries it
          _timeline = parse(res['timeline']);
        } else {
          _timeline = [..._timeline, ...parse(res['timeline'])];
        }
        _nextBefore = res['next_before'] as String?;
        _loaded = true;
      });
      if (first) WidgetService.updateMemories([for (final m in [..._onThisDay, ..._timeline]) ...m.media]);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.extentAfter < 600 && _nextBefore != null && !_loading && _error == null) _fetch();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Memories'), actions: const [MeAvatarButton(), SizedBox(width: 8)]),
      body: !_loaded
          ? (_error != null ? ErrorRetry(_error!, _refresh) : const Waiting())
          : RefreshIndicator(
              color: Palette.ink,
              onRefresh: _refresh,
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (_onThisDay.isNotEmpty) SliverToBoxAdapter(child: _OnThisDay(_onThisDay)),
                    if (_timeline.isEmpty && _onThisDay.isEmpty)
                      const SliverFillRemaining(hasScrollBody: false, child: _Empty())
                    else
                      SliverList.builder(
                        itemCount: _timeline.length,
                        itemBuilder: (_, i) => _DayEntry(_timeline[i]),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                        child: _error != null
                            ? Row(children: [
                                Expanded(
                                    child: Text("Couldn't load more.", style: TextStyle(color: Palette.inkSoft))),
                                TextButton(onPressed: _fetch, child: const Text('Try again')),
                              ])
                            : _loading
                                ? Center(child: CircularProgressIndicator(color: Palette.ink))
                                : const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Nothing here yet', style: HuddleTheme.display(40)),
          const SizedBox(height: 12),
          Text(
            "Add photos to a day on the calendar and they'll show up here.",
            style: TextStyle(fontSize: 17, color: Palette.inkSoft, height: 1.35),
          ),
        ]),
      );
}

class _OnThisDay extends StatelessWidget {
  final List<Memory> memories;
  const _OnThisDay(this.memories);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text('On this day', style: HuddleTheme.display(22)),
        ),
        SizedBox(
          height: 220,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: memories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final m = memories[i];
              final cover = m.media.isEmpty ? null : m.media.first;
              final ev = m.events.where((e) => !e.busy).firstOrNull;
              final bet = m.bets.firstOrNull;
              final title = ev?.title ?? bet?.title;
              final slab = ev == null ? Palette.ink : parseHex(ev.color, Session.instance.colorOf(ev.ownerId));
              return Semantics(
                button: true,
                label: '${agoLabel(m.day, now)}, ${title ?? 'photos'}',
                child: GestureDetector(
                  onTap: () => cover != null
                      ? openMediaViewer(context, m.media, 0)
                      : ev != null
                          ? Navigator.of(context)
                              .push(MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: ev.id, occurrenceStart: ev.startsAt, occurrenceEnd: ev.endsAt)))
                          : bet != null
                              ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => BetScreen(bet.id)))
                              : null,
                  child: Container(
                    width: 170,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: slab,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.fromBorderSide(inkSide),
                    ),
                    child: Stack(fit: StackFit.expand, children: [
                      if (cover != null) MediaThumb(cover, radius: BorderRadius.zero),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          color: cover != null ? Palette.ink : null,
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(agoLabel(m.day, now),
                                style: HuddleTheme.display(18, color: cover != null ? Palette.paper : onColor(slab))),
                            if (title != null)
                              Text(title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: cover != null ? Palette.paper : onColor(slab))),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _DayEntry extends StatelessWidget {
  final Memory memory;
  const _DayEntry(this.memory);

  @override
  Widget build(BuildContext context) {
    final d = DateTime.parse(memory.day);
    final now = DateTime.now();
    final events = memory.events.where((e) => !e.busy).toList(); // never show hidden titles
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${d.day}', style: HuddleTheme.display(56)),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(DateFormat(d.year == now.year ? 'MMMM' : 'MMMM y').format(d), style: HuddleTheme.display(20)),
                Text('${DateFormat('EEEE').format(d)} · ${agoLabel(memory.day, now)}',
                    style: TextStyle(color: Palette.inkSoft)),
              ]),
            ),
          ),
        ]),
        if (events.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final e in events) _EventSlab(e)]),
        ],
        if (memory.media.isNotEmpty) ...[
          const SizedBox(height: 14),
          Mosaic(memory.media),
        ],
        for (final b in memory.bets)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BetScreen(b.id))),
              child: DoneCard(b, compact: true),
            ),
          ),
        const SizedBox(height: 12),
        const Divider(),
      ]),
    );
  }
}

class _EventSlab extends StatelessWidget {
  final EventView e;
  const _EventSlab(this.e);
  @override
  Widget build(BuildContext context) {
    final c = parseHex(e.color, Session.instance.colorOf(e.ownerId));
    final fg = onColor(c);
    return Material(
      color: c,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: inkSide),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id, occurrenceStart: e.startsAt, occurrenceEnd: e.endsAt))),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (e.kind == 'trip') ...[Icon(Icons.luggage_outlined, size: 18, color: fg), const SizedBox(width: 6)],
              Flexible(
                child: Text(e.title ?? 'Plan',
                    style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15),
                    overflow: TextOverflow.ellipsis),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Rows of the mosaic: list of item counts per row. One hero row for odd
/// counts, then pairs/triples; capped at [max] tiles (the last shows "+N").
List<int> mosaicRows(int count, {int max = 7}) {
  final n = count < max ? count : max;
  if (n == 0) return [];
  final rows = <int>[];
  var left = n;
  if (n.isOdd) {
    rows.add(1);
    left--;
  }
  while (left > 0) {
    final take = left == 4 || left == 2 ? 2 : (left >= 3 ? 3 : left);
    rows.add(take);
    left -= take;
  }
  return rows;
}

class Mosaic extends StatelessWidget {
  final List<Media> media;
  const Mosaic(this.media, {super.key});

  @override
  Widget build(BuildContext context) {
    final rows = mosaicRows(media.length);
    final shown = rows.fold(0, (a, b) => a + b);
    var i = 0;
    return Column(children: [
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: AspectRatio(
            aspectRatio: r == 1 ? 16 / 10 : r * 1.0,
            child: Row(children: [
              for (var k = 0; k < r; k++, i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: k == 0 ? 0 : 6),
                    child: _tile(context, i, more: i == shown - 1 ? media.length - shown : 0),
                  ),
                ),
            ]),
          ),
        ),
    ]);
  }

  Widget _tile(BuildContext context, int index, {required int more}) {
    final thumb = MediaThumb(media[index], onTap: () async {
      if (await openMediaViewer(context, media, index) && context.mounted) {
        context.findAncestorStateOfType<_MemoriesScreenState>()?._refresh();
      }
    });
    if (more <= 0) return thumb;
    return Stack(fit: StackFit.expand, children: [
      thumb,
      IgnorePointer(
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Palette.ink.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
          child: Text('+$more', style: HuddleTheme.display(28, color: Palette.paper)),
        ),
      ),
    ]);
  }
}
