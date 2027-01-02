import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../calendar/calendar_math.dart';
import '../challenges/challenge_model.dart';
import '../challenges/challenges_screen.dart' show loadChallenges;
import '../friends/common.dart';
import 'bet_model.dart';
import 'bets_screen.dart' show PeopleChips;

/// Bets close for a challenge once its last day starts.
bool canBetOn(Challenge c, DateTime now) => !c.pending && dateOnly(now).isBefore(c.end);

/// Resolves to the new bet, or null if it was closed.
Future<Bet?> showNewBetSheet(BuildContext context, {Challenge? challenge}) => showModalBottomSheet<Bet>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _NewBet(challenge),
    );

class _NewBet extends StatefulWidget {
  final Challenge? challenge; // fixed when opened from a challenge
  const _NewBet(this.challenge);
  @override
  State<_NewBet> createState() => _NewBetState();
}

class _NewBetState extends State<_NewBet> {
  final _title = TextEditingController();
  final _emoji = TextEditingController();
  final _dare = TextEditingController();
  late Challenge? _challenge = widget.challenge;
  late Future<List<Challenge>> _challenges = _load();
  final _mates = <int>{}, _rivals = <int>{};
  DateTime? _deadline;
  bool _withJudge = false;
  int? _judge;
  bool _secret = false;
  bool _busy = false;
  String? _error;

  Future<List<Challenge>> _load() async => widget.challenge != null
      ? const []
      : [for (final c in await loadChallenges()) if (canBetOn(c, DateTime.now())) c];

  @override
  void dispose() {
    for (final t in [_title, _emoji, _dare]) {
      t.dispose();
    }
    super.dispose();
  }

  /// Everyone who can be in this bet, except me.
  List<int> get _people => [
        for (final m in Session.instance.members)
          if (m.id != Session.instance.user?.id && (_challenge?.participants.contains(m.id) ?? true)) m.id,
      ];

  /// The next thing to fill in, or null when it's ready to send.
  String? get _missing {
    if (_title.text.trim().isEmpty) return 'Say what the bet is.';
    if (_rivals.isEmpty) return "Pick who you're betting against.";
    if (_dare.text.trim().isEmpty) return 'Add a dare.';
    if (_challenge != null) return null;
    if (_deadline == null) return 'Pick a deadline.';
    if (_withJudge && _judge == null) return 'Pick a judge.';
    return null;
  }

  void _pickChallenge(Challenge? c) => setState(() {
        _challenge = c;
        _mates.retainAll(_people);
        _rivals.retainAll(_people);
      });

  /// Nobody can be on two sides, or judge a bet they're in.
  void _pick(Set<int> side, int id, bool on) => setState(() {
        on ? side.add(id) : side.remove(id);
        if (_judge == id) _judge = null;
      });

  Future<void> _pickDeadline() async {
    final now = DateTime.now();
    final start = _deadline ?? addDays(dateOnly(now), 1).add(const Duration(hours: 21));
    final d = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: dateOnly(now),
      lastDate: addDays(now, 365),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
    if (t == null || !mounted) return;
    final picked = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    setState(() {
      final past = !picked.isAfter(DateTime.now());
      _error = past ? 'The deadline has to be in the future.' : null;
      if (!past) _deadline = picked;
    });
  }

  Future<void> _save() async {
    final emoji = _emoji.text.trim();
    final c = _challenge;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await Api.instance.post('/bets', {
        'title': _title.text.trim(),
        'emoji': emoji.isEmpty ? null : emoji,
        'dare': _dare.text.trim(),
        'side_a': _mates.toList(),
        'side_b': _rivals.toList(),
        'secret': _secret,
        if (c != null) 'challenge_id': c.id,
        if (c == null) ...{
          'deadline': _deadline!.toUtc().toIso8601String(),
          'decider': _withJudge ? 'judge' : 'agree',
          if (_withJudge) 'judge_id': _judge,
        },
      });
      if (mounted) Navigator.pop(context, Bet.fromJson(res as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const bold = TextStyle(fontWeight: FontWeight.w700, fontSize: 16);
    final soft = TextStyle(color: Palette.inkSoft);
    final people = _people;
    final missing = _missing;
    // The sheet's own useSafeArea leaves out the bottom, where the phone's navigation bar is.
    return SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('New bet', style: HuddleTheme.display(28)),
              const SizedBox(height: 14),
              Row(children: [
                SizedBox(
                  width: 72,
                  child: TextField(
                    controller: _emoji,
                    textAlign: TextAlign.center,
                    maxLength: 8,
                    decoration: const InputDecoration(hintText: '🤝', counterText: ''),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _title,
                    onChanged: (_) => setState(() {}),
                    maxLength: 60,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: "What's the bet?", counterText: ''),
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              if (widget.challenge != null)
                Text('On the challenge "${widget.challenge!.title}". Check-ins decide who wins.', style: soft)
              else
                _challengePicker(bold, soft),
              const SizedBox(height: 20),
              const Text('Your side', style: bold),
              Text('You, plus anyone you pick.', style: soft),
              const SizedBox(height: 6),
              PeopleChips(
                key: const ValueKey('side-a'),
                people: [for (final id in people) if (!_rivals.contains(id)) id],
                selected: _mates,
                onChanged: (id, on) => _pick(_mates, id, on),
              ),
              const SizedBox(height: 20),
              const Text('Against', style: bold),
              if (people.isEmpty)
                Text(_challenge == null ? 'Nobody else in the crew yet.' : 'Nobody else has joined this challenge yet.', style: soft),
              const SizedBox(height: 6),
              PeopleChips(
                key: const ValueKey('side-b'),
                people: [for (final id in people) if (!_mates.contains(id)) id],
                selected: _rivals,
                onChanged: (id, on) => _pick(_rivals, id, on),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _dare,
                onChanged: (_) => setState(() {}),
                maxLength: 200,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                    labelText: 'Dare for the losers', helperText: 'Like 50 push-ups, or chai for everyone', counterText: ''),
              ),
              if (_challenge == null) ...[
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _pickDeadline,
                  icon: const Icon(Icons.schedule_rounded),
                  label: Text(_deadline == null ? 'Pick a deadline' : 'Until ${DateFormat('EEE d MMM, HH:mm').format(_deadline!)}'),
                ),
                const SizedBox(height: 20),
                const Text('Who decides?', style: bold),
                const SizedBox(height: 6),
                Wrap(spacing: 8, children: [
                  ChoiceChip(
                    label: const Text('Both sides agree'),
                    selected: !_withJudge,
                    onSelected: (_) => setState(() => _withJudge = false),
                  ),
                  ChoiceChip(
                    label: const Text('A judge'),
                    selected: _withJudge,
                    onSelected: (_) => setState(() => _withJudge = true),
                  ),
                ]),
                if (_withJudge) ...[
                  const SizedBox(height: 6),
                  Text('Someone on neither side. Their answer is final.', style: soft),
                  const SizedBox(height: 6),
                  PeopleChips(
                    key: const ValueKey('judge'),
                    people: [for (final id in people) if (!_mates.contains(id) && !_rivals.contains(id)) id],
                    selected: {?_judge},
                    onChanged: (id, on) => setState(() => _judge = on ? id : null),
                  ),
                ],
              ],
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Keep it secret', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Only the people in the bet can see it.'),
                value: _secret,
                activeThumbColor: Palette.paper,
                activeTrackColor: Palette.ink,
                onChanged: (v) => setState(() => _secret = v),
              ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FormError(_error),
            if (_error == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(missing ?? 'It starts once everyone accepts.', style: soft),
              ),
            FilledButton(onPressed: _busy || missing != null ? null : _save, child: Text(_busy ? 'Sending…' : 'Place bet')),
          ]),
        ),
      ]),
    );
  }

  Widget _challengePicker(TextStyle bold, TextStyle soft) => FutureBuilder(
        future: _challenges,
        builder: (context, snap) {
          if (snap.hasError) {
            return Row(children: [
              Expanded(child: Text("Your challenges didn't load.", style: soft)),
              TextButton(onPressed: () => setState(() { _challenges = _load(); }), child: const Text('Try again')),
            ]);
          }
          final list = snap.data ?? const <Challenge>[];
          if (list.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Bet on', style: bold),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 4, children: [
              ChoiceChip(label: const Text('Anything'), selected: _challenge == null, onSelected: (_) => _pickChallenge(null)),
              for (final c in list)
                ChoiceChip(
                  label: Text('${c.emoji ?? '🎯'} ${c.title}', overflow: TextOverflow.ellipsis),
                  selected: _challenge?.id == c.id,
                  onSelected: (_) => _pickChallenge(c),
                ),
            ]),
            if (_challenge != null) ...[const SizedBox(height: 6), Text('Check-ins decide who wins.', style: soft)],
          ]);
        },
      );
}
