import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../calendar/calendar_math.dart';
import '../friends/common.dart';
import '../friends/groups.dart' show formerMembers;
import 'challenge_model.dart';
import 'challenge_screen.dart';

/// Bumped after any challenge change so the calendar reloads its check-in items.
final challengesChanged = ValueNotifier<int>(0);
void bumpChallenges() => challengesChanged.value++;

Future<List<Challenge>> loadChallenges() async {
  final list = await Api.instance.get('/challenges') as List;
  return list.map((j) => Challenge.fromJson(j as Map<String, dynamic>)).toList();
}

/// My check-in days for the calendar window, for GET /challenges/days.
Future<List<ChallengeDay>> loadChallengeDays(DateTime from, DateTime to) async {
  final list = await Api.instance.get('/challenges/days?from=${dayKey(from)}&to=${dayKey(to)}') as List;
  return list.map((j) => ChallengeDay.fromJson(j as Map<String, dynamic>)).toList();
}

class ChallengesScreen extends StatefulWidget {
  const ChallengesScreen({super.key});
  @override
  State<ChallengesScreen> createState() => _ChallengesScreenState();
}

class _ChallengesScreenState extends State<ChallengesScreen> {
  late Future<List<Challenge>> _future = loadChallenges();

  void _reload() => setState(() {
        _future = loadChallenges();
      });

  Future<void> _new() async {
    if (await showChallengeEditor(context, null) == true) _reload();
  }

  Future<void> _answer(Challenge c, bool accept) async {
    try {
      await Api.instance.post('/challenges/${c.id}/${accept ? 'accept' : 'decline'}');
      bumpChallenges();
      _reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _open(Challenge c) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChallengeScreen(c.id)));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Challenges'), actions: [
        TextButton.icon(onPressed: _new, icon: const Icon(Icons.add_rounded), label: const Text('New')),
        const SizedBox(width: 8),
      ]),
      body: FutureBuilder(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: Waiting());
          if (snap.hasError) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text("Challenges didn't load.", style: TextStyle(color: Palette.inkSoft)),
                TextButton(onPressed: _reload, child: const Text('Try again')),
              ]),
            );
          }
          final all = snap.data!;
          final invites = all.where((c) => c.pending).toList();
          final mine = all.where((c) => !c.pending).toList();
          final today = dateOnly(DateTime.now());
          final running = mine.where((c) => !challengeOver(c, today)).toList();
          final done = mine.where((c) => challengeOver(c, today)).toList();
          return RefreshIndicator(
            color: Palette.ink,
            onRefresh: () async {
              _reload();
              await _future.catchError((_) => <Challenge>[]);
            },
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
              if (invites.isNotEmpty) ...[
                Text('Invites', style: HuddleTheme.display(24)),
                const SizedBox(height: 8),
                for (final c in invites)
                  ChallengeCard(c, onTap: () => _open(c), trailing: Wrap(spacing: 4, children: [
                    TextButton(onPressed: () => _answer(c, false), child: const Text('Decline')),
                    FilledButton(onPressed: () => _answer(c, true), child: const Text('Join')),
                  ])),
                const SizedBox(height: 22),
              ],
              if (all.isEmpty)
                const EmptyNote('No challenges yet',
                    'Pick a goal like "Gym, 5 days a week", invite friends and tick off each day you go.'),
              for (final c in running) ChallengeCard(c, onTap: () => _open(c)),
              if (done.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text('Finished', style: HuddleTheme.display(24)),
                const SizedBox(height: 8),
                for (final c in done) ChallengeCard(c, onTap: () => _open(c)),
              ],
            ]),
          );
        },
      ),
    );
  }
}

class ChallengeCard extends StatelessWidget {
  final Challenge c;
  final VoidCallback onTap;
  final Widget? trailing;
  const ChallengeCard(this.c, {super.key, required this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final f = DateFormat('d MMM');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Palette.paperDeep,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: inkSide),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(c.emoji ?? '🎯', style: const TextStyle(fontSize: 26)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: HuddleTheme.display(20)),
                    Text(
                      [
                        '${c.goalPerWeek} day${c.goalPerWeek == 1 ? '' : 's'} a week',
                        '${f.format(c.start)} – ${f.format(c.end)}',
                        if (c.place != null) c.place!,
                        if (c.locationCheck) 'location check',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Palette.inkSoft),
                    ),
                  ]),
                ),
              ]),
              if (trailing != null) Align(alignment: Alignment.centerRight, child: trailing),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Create (c == null) or edit a challenge I own. Resolves to true if anything changed.
Future<bool?> showChallengeEditor(BuildContext context, Challenge? c) => showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _Editor(c),
    );

class _Editor extends StatefulWidget {
  final Challenge? c;
  const _Editor(this.c);
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final _title = TextEditingController(text: widget.c?.title);
  late final _emoji = TextEditingController(text: widget.c?.emoji);
  late final _place = TextEditingController(text: widget.c?.place);
  late final _reward = TextEditingController(text: widget.c?.reward);
  late int _goal = widget.c?.goalPerWeek ?? 5;
  late DateTime _start = widget.c?.start ?? dateOnly(DateTime.now());
  late DateTime _end = widget.c?.end ?? addDays(dateOnly(DateTime.now()), 29);
  late final Set<int> _people = {...?widget.c?.memberIds, ...?widget.c?.pendingIds};
  late bool _locationCheck = widget.c?.locationCheck ?? false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final t in [_title, _emoji, _place, _reward]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(bool start) async {
    final d = await showDatePicker(
      context: context,
      initialDate: start ? _start : _end,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d == null) return;
    setState(() {
      if (start) {
        _start = d;
        if (_end.isBefore(d)) _end = d;
      } else {
        _end = d.isBefore(_start) ? _start : d;
      }
    });
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) return setState(() => _error = 'Give the challenge a name.');
    String? opt(TextEditingController t) => t.text.trim().isEmpty ? null : t.text.trim();
    final body = {
      'title': title,
      'emoji': opt(_emoji),
      'place': opt(_place),
      'reward': opt(_reward),
      'goal_per_week': _goal,
      'start_day': dayKey(_start),
      'end_day': dayKey(_end),
      'location_check': _locationCheck,
      'member_ids': _people.toList(),
    };
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.c == null) {
        await Api.instance.post('/challenges', body);
      } else {
        await Api.instance.patch('/challenges/${widget.c!.id}', body);
      }
      bumpChallenges();
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = DateFormat('EEE d MMM yyyy');
    final me = Session.instance.user?.id;
    final others = Session.instance.members.where((m) => m.id != me).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.c == null ? 'New challenge' : 'Edit challenge', style: HuddleTheme.display(24)),
          const SizedBox(height: 14),
          Row(children: [
            SizedBox(
              width: 72,
              child: TextField(controller: _emoji, decoration: const InputDecoration(labelText: 'Emoji'), maxLength: 4, buildCounter: _noCounter),
            ),
            const SizedBox(width: 12),
            Expanded(child: TextField(controller: _title, decoration: const InputDecoration(labelText: 'Name, e.g. Gym'), maxLength: 60, buildCounter: _noCounter)),
          ]),
          TextField(controller: _place, decoration: const InputDecoration(labelText: 'Place (optional)'), maxLength: 80, buildCounter: _noCounter),
          const SizedBox(height: 14),
          Text('Goal: days per week', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (var n = 1; n <= 7; n++)
              ChoiceChip(label: Text('$n'), selected: _goal == n, onSelected: (_) => setState(() => _goal = n)),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            OutlinedButton(onPressed: () => _pick(true), child: Text('From ${f.format(_start)}')),
            OutlinedButton(onPressed: () => _pick(false), child: Text('To ${f.format(_end)}')),
          ]),
          TextField(controller: _reward, decoration: const InputDecoration(labelText: 'Reward or bet (optional), e.g. loser buys dinner'), maxLength: 200, buildCounter: _noCounter),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Location check', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Everyone saves their own spot, like their gym, and can only check in there, on the day.'),
            value: _locationCheck,
            activeThumbColor: Palette.paper,
            activeTrackColor: Palette.ink,
            onChanged: (v) => setState(() => _locationCheck = v),
          ),
          const SizedBox(height: 10),
          const Text('Who is in?', style: TextStyle(fontWeight: FontWeight.w700)),
          Text('They get an invite. Only people in the challenge see it.', style: TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final m in others)
              FilterChip(
                label: Text(m.displayName, overflow: TextOverflow.ellipsis),
                selected: _people.contains(m.id),
                onSelected: (on) => setState(() => on ? _people.add(m.id) : _people.remove(m.id)),
              ),
            for (final id in formerMembers(_people, Session.instance.members, me))
              FilterChip(
                label: const Text('Former member'),
                selected: true,
                onSelected: (_) => setState(() => _people.remove(id)),
              ),
          ]),
          const SizedBox(height: 14),
          FormError(_error),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: _busy ? null : _save, child: Text(widget.c == null ? 'Start challenge' : 'Save')),
          ),
        ]),
      ),
    );
  }

  static Widget? _noCounter(BuildContext _, {required int currentLength, required bool isFocused, required int? maxLength}) => null;
}
