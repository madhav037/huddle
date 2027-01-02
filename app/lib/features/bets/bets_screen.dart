import 'package:flutter/material.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/ui.dart' show PickChip;
import '../friends/common.dart';
import '../friends/groups.dart' show AvatarRow, SecretTag;
import 'bet_model.dart';
import 'bet_screen.dart';
import 'new_bet_sheet.dart';

const _groups = [
  ('Live', {'waiting', 'live', 'deciding', 'disputed'}, 'No bets running', 'Bet a friend on a challenge, or on anything. The loser does a dare.'),
  ('Dare owed', {'owed'}, 'Nobody owes a dare', 'When a bet is lost, the dare waits here until there is proof.'),
  ('Done', {'done', 'even', 'off'}, 'Nothing finished yet', 'Bets that are over end up here.'),
];

class BetsScreen extends StatefulWidget {
  const BetsScreen({super.key});
  @override
  State<BetsScreen> createState() => _BetsScreenState();
}

class _BetsScreenState extends State<BetsScreen> {
  late Future<List<Bet>> _future = fetchBets();
  int _group = 0;

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = fetchBets();
    });
  }

  /// "Dare owed · 1": how many in this group wait on me.
  String _chip(int i, List<Bet> all) {
    final me = Session.instance.user?.id ?? -1;
    final n = all.where((b) => _groups[i].$2.contains(b.status) && needsMe(b, me)).length;
    return n == 0 ? _groups[i].$1 : '${_groups[i].$1} · $n';
  }

  Future<void> _new() async {
    if (await showNewBetSheet(context) == null || !mounted) return;
    setState(() => _group = 0);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final (_, statuses, emptyTitle, emptyBody) = _groups[_group];
    return Scaffold(
      appBar: AppBar(title: const Text('Bets'), actions: [
        TextButton.icon(onPressed: _new, icon: const Icon(Icons.add_rounded), label: const Text('New')),
        const SizedBox(width: 8),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: FutureBuilder(
            future: _future,
            builder: (context, snap) => Wrap(spacing: 8, children: [
              for (var i = 0; i < _groups.length; i++)
                ChoiceChip(
                  label: Text(_chip(i, snap.data ?? const [])),
                  selected: _group == i,
                  showCheckmark: false,
                  selectedColor: Palette.ink,
                  side: inkSide,
                  labelStyle: TextStyle(color: _group == i ? Palette.paper : Palette.ink, fontWeight: FontWeight.w600),
                  onSelected: (_) => setState(() => _group = i),
                ),
            ]),
          ),
        ),
        Expanded(
          child: AsyncView<List<Bet>>(
            future: _future,
            onRetry: _reload,
            builder: (context, all) {
              final bets = all.where((b) => statuses.contains(b.status)).toList();
              return RefreshIndicator(
                color: Palette.ink,
                onRefresh: () async {
                  _reload();
                  await _future.catchError((_) => <Bet>[]);
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                  children: [
                    if (bets.isEmpty) EmptyNote(emptyTitle, emptyBody),
                    for (final b in bets) BetCard(b, onClosed: _reload),
                  ],
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// A bet as a match-up: the two sides face each other above a strip with the dare and where it stands.
class BetCard extends StatelessWidget {
  final Bet bet;
  final VoidCallback? onClosed; // back from the bet: it may have changed
  const BetCard(this.bet, {super.key, this.onClosed});

  @override
  Widget build(BuildContext context) {
    final me = Session.instance.user?.id ?? -1;
    final line = statusLine(bet, me, Session.instance.nameOf);
    final mine = needsMe(bet, me);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Palette.paperDeep,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: inkSide),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BetScreen(bet.id)));
            onClosed?.call();
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(bet.emoji ?? '🤝', style: const TextStyle(fontSize: 22)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(bet.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: HuddleTheme.display(20)),
                  ),
                  if (bet.secret) const Padding(padding: EdgeInsets.only(left: 8), child: SecretTag()),
                  if (mine)
                    Semantics(
                      label: 'Needs you',
                      child: Container(
                        width: 12,
                        height: 12,
                        margin: const EdgeInsets.only(left: 8, top: 4),
                        decoration: const BoxDecoration(color: Palette.tomato, shape: BoxShape.circle),
                      ),
                    ),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: _Side(bet, 'a')),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text('vs', style: HuddleTheme.display(18, color: Palette.inkSoft)),
                  ),
                  Expanded(child: _Side(bet, 'b')),
                ]),
                if (bet.isChallenge && bet.status == 'live' && bet.scoreA != null && bet.scoreB != null) ...[
                  const SizedBox(height: 12),
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: '${scoreText(bet.scoreA!)} – ${scoreText(bet.scoreB!)}', style: HuddleTheme.display(28)),
                      TextSpan(text: ' ${scoreUnit(bet)}', style: TextStyle(color: Palette.inkSoft)),
                    ]),
                    textAlign: TextAlign.center,
                  ),
                ],
              ]),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: BoxDecoration(color: Palette.paper, border: Border(top: inkSide)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // While it is owed the status line already names the dare.
                if (bet.status != 'owed' || !line.endsWith(': ${bet.dare}'))
                  Text('Dare: ${bet.dare}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Palette.inkSoft)),
                Text(line,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, color: Palette.ink)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// One side of a card: faces over names, mirrored for side B. The side that lost is dimmed.
class _Side extends StatelessWidget {
  final Bet bet;
  final String side;
  const _Side(this.bet, this.side);

  @override
  Widget build(BuildContext context) {
    final left = side == 'a';
    final ids = left ? bet.sideA : bet.sideB;
    final lost = bet.loserIds.isNotEmpty && bet.winner != side;
    return Column(crossAxisAlignment: left ? CrossAxisAlignment.start : CrossAxisAlignment.end, children: [
      AvatarRow(ids, max: 3),
      const SizedBox(height: 6),
      Text(
        joinNames(ids.map(Session.instance.nameOf)),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: left ? TextAlign.start : TextAlign.end,
        style: TextStyle(fontWeight: FontWeight.w700, color: lost ? Palette.inkSoft : Palette.ink),
      ),
    ]);
  }
}

/// A named set of people chips, used for both sides and the judge.
class PeopleChips extends StatelessWidget {
  final List<int> people;
  final Set<int> selected;
  final void Function(int id, bool on) onChanged;
  const PeopleChips({super.key, required this.people, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 4, children: [
        for (final id in people)
          PickChip(
            label: Session.instance.nameOf(id),
            dot: Session.instance.colorOf(id),
            selected: selected.contains(id),
            onSelected: (on) => onChanged(id, on),
          ),
      ]);
}
