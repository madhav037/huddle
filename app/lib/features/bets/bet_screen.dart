import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../challenges/challenge_model.dart' show Challenge;
import '../friends/common.dart';
import '../friends/groups.dart' show SecretTag;
import '../media/media_thumb.dart';
import '../media/media_viewer.dart';
import '../media/pick_media.dart';
import '../media/upload.dart';
import 'bet_model.dart';
import 'done_card.dart';

const _amber = Color(0xFFF2A541); // same amber as the + button; always under dark text
const _onAmber = Color(0xFF161412);

String _names(List<int> ids) => joinNames(ids.map(Session.instance.nameOf));

class BetScreen extends StatefulWidget {
  final int id;
  const BetScreen(this.id, {super.key});
  @override
  State<BetScreen> createState() => _BetScreenState();
}

class _BetScreenState extends State<BetScreen> {
  final _card = GlobalKey();
  Bet? _bet;
  Object? _error;
  bool _busy = false;
  bool _locationCheck = false; // the challenge only counts location-checked days
  bool _changing = false; // showing "Who won?" again after my side answered
  double? _upload;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      final b = Bet.fromJson(await Api.instance.get('/bets/${widget.id}') as Map<String, dynamic>);
      if (mounted) setState(() => _bet = b);
      _loadRule(b).ignore();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.status == 404) {
        // Cancelled, deleted, or no longer mine to see.
        setState(() {
          _bet = null;
          _error = 'This bet is gone.';
        });
      } else {
        _bet == null ? setState(() => _error = e) : toast(context, e.message);
      }
    }
  }

  /// The bet doesn't say whether its challenge checks locations. Without it (I'm not in the challenge, it's deleted) the line is left out.
  Future<void> _loadRule(Bet b) async {
    if (!b.isChallenge || b.challengeId == null) return;
    final c = Challenge.fromJson(await Api.instance.get('/challenges/${b.challengeId}') as Map<String, dynamic>);
    if (mounted) setState(() => _locationCheck = c.locationCheck);
  }

  /// Runs [action]; the server answers with the changed bet. [leave] is for when I'm no longer part of it.
  Future<void> _run(Future<dynamic> Function() action, {bool leave = false}) async {
    setState(() => _busy = true);
    try {
      final res = await action();
      fetchBets().ignore(); // the Crew badge
      if (!mounted) return;
      if (leave) return Navigator.pop(context);
      setState(() {
        _bet = Bet.fromJson(res as Map<String, dynamic>);
        _changing = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      toast(context, e.message);
      _load(); // someone else may have moved the bet on
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<dynamic> _post(String path, [Object? body]) => Api.instance.post('/bets/${widget.id}/$path', body);

  Future<bool> _sure(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Go back')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
          ],
        ),
      ) ??
      false;

  Future<void> _answer(Bet b, String winner, String label) async {
    if (myRole(b, _me) == 'judge' &&
        !await _sure(winner == 'even' ? 'Call it even?' : '$label won?', "A judge's answer is final.", 'Yes')) {
      return;
    }
    await _run(() => _post('answer', {'winner': winner}));
  }

  Future<void> _decline(Bet b) async {
    final judging = b.status != 'waiting';
    if (!await _sure(judging ? "Can't judge this?" : 'Decline this bet?',
        judging ? 'They can ask someone else.' : 'The bet is called off for everyone.', judging ? "I can't" : 'Decline')) {
      return;
    }
    await _run(() => _post('decline'), leave: true);
  }

  Future<void> _askJudge(Bet b) async {
    final people = [
      for (final m in Session.instance.members)
        if (!b.sideA.contains(m.id) && !b.sideB.contains(m.id) && m.id != b.judgeId) m,
    ];
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          Text('Who should judge?', style: HuddleTheme.display(24)),
          const SizedBox(height: 6),
          Text('Their answer is final.', style: TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 8),
          if (people.isEmpty) const EmptyNote('Nobody left to ask', 'Everyone in the crew is already in this bet.'),
          for (final m in people)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Avatar(m, size: 40),
              title: Text(m.displayName, style: const TextStyle(fontSize: 16)),
              onTap: () => Navigator.pop(c, m.id),
            ),
        ]),
      ),
    );
    if (id != null) await _run(() => _post('judge', {'user_id': id}));
  }

  Future<void> _postProof() async {
    final picked = await pickMedia(context, multi: false);
    if (picked == null || !mounted) return;
    final caption = await askText(context, title: 'Post your proof', hint: 'Caption (optional)', yes: 'Post');
    if (caption == null) return;
    final video = picked.kind == 'video';
    await _run(() async {
      try {
        final cloud = await uploadToCloudinary(picked.files.first, video ? 'video' : 'image', onProgress: (p) {
          if (mounted) setState(() => _upload = p);
        });
        final url = cloud['secure_url'] as String;
        return await _post('proofs', {
          'url': url,
          'thumb_url': thumbFor(url, picked.kind),
          'public_id': cloud['public_id'],
          'kind': video ? 'video' : 'image',
          if (caption.trim().isNotEmpty) 'caption': caption.trim(),
        });
      } on ApiException {
        rethrow;
      } catch (_) {
        throw ApiException(0, "The upload didn't finish. Try again.");
      } finally {
        _upload = null;
      }
    });
  }

  Future<void> _review(BetProof p, bool ok) async {
    String? note;
    if (!ok) {
      note = await askText(context, title: 'Not enough?', hint: 'What is missing (optional)', yes: 'Send back');
      if (note == null) return;
      note = note.trim();
    }
    await _run(() => _post('proofs/${p.id}/review', {'ok': ok, if (note != null && note.isNotEmpty) 'note': note}));
  }

  Future<void> _letGo(Bet b) async {
    if (await _sure('Let it go?', '${_names(b.owingIds)} won\'t have to do the dare. The bet is done.', 'Let it go')) {
      await _run(() => _post('let-go'));
    }
  }

  Future<void> _share(Bet b) async {
    setState(() => _busy = true);
    try {
      final url = doneImage(b);
      if (url != null) {
        // Wait for the proof to load, so it isn't missing from the picture.
        await precacheImage(NetworkImage(url), context, onError: (_, _) {});
        await WidgetsBinding.instance.endOfFrame;
      }
      await shareDoneCard(_card);
    } catch (_) {
      if (mounted) toast(context, "Couldn't share the picture. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int get _me => Session.instance.user?.id ?? -1;

  @override
  Widget build(BuildContext context) {
    final b = _bet;
    final cancel = b != null && b.status == 'waiting' && b.creatorId == _me;
    return Scaffold(
      appBar: AppBar(title: const Text('Bet'), actions: [
        if (cancel || (b != null && Session.instance.isAdmin))
          PopupMenuButton<String>(
            enabled: !_busy,
            onSelected: (_) async {
              if (await _sure(cancel ? 'Cancel this bet?' : 'Delete this bet?', 'It goes away for everyone.',
                  cancel ? 'Cancel bet' : 'Delete')) {
                await _run(() => Api.instance.delete('/bets/${widget.id}'), leave: true);
              }
            },
            itemBuilder: (_) => [PopupMenuItem(value: 'delete', child: Text(cancel ? 'Cancel bet' : 'Delete bet'))],
          ),
      ]),
      body: b != null
          ? RefreshIndicator(color: Palette.ink, onRefresh: _load, child: _body(b))
          : _error != null
              ? ErrorRetry(_error!, _load)
              : const Waiting(),
    );
  }

  Widget _body(Bet b) {
    final soft = TextStyle(color: Palette.inkSoft, fontSize: 15);
    final actions = _actions(b);
    final proofs = _latestProofs(b);
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (b.status == 'done') ...[
          RepaintBoundary(
            key: _card,
            // Solid behind the rounded corners: chats show a see-through picture on black.
            child: ColoredBox(color: Palette.paper, child: Padding(padding: const EdgeInsets.all(4), child: DoneCard(b))),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : () => _share(b),
            icon: const Icon(Icons.ios_share_rounded),
            label: const Text('Share'),
          ),
        ] else ...[
          Text('${b.emoji ?? '🤝'}  ${b.title}', style: HuddleTheme.display(32)),
          const SizedBox(height: 8),
          Text(statusLine(b, _me, Session.instance.nameOf), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ],
        if (b.secret) const Padding(padding: EdgeInsets.only(top: 10), child: Align(alignment: Alignment.centerLeft, child: SecretTag())),
        const SizedBox(height: 20),
        _Board(b),
        if (b.status != 'done') ...[
          const SizedBox(height: 20),
          Text('The dare', style: soft),
          const SizedBox(height: 4),
          Text(b.dare, style: HuddleTheme.display(22, weight: FontWeight.w700)),
        ],
        const SizedBox(height: 12),
        Text(
          switch (b.decider) {
            'auto' => 'On the challenge "${b.challengeTitle ?? 'Deleted challenge'}". The side with more check-ins per person wins.${_locationCheck ? ' Only location-checked days count.' : ''}',
            _ when b.judgeId != null => '${Session.instance.nameOf(b.judgeId!)} is the judge.',
            'judge' => 'A judge decides.',
            _ => 'Both sides agree on who won.',
          },
          style: soft,
        ),
        if (actions.isNotEmpty) ...[const SizedBox(height: 22), ...actions],
        if (proofs.isNotEmpty) ...[
          const SizedBox(height: 28),
          Text('Proof', style: HuddleTheme.display(24)),
          const SizedBox(height: 10),
          for (final p in proofs) _proof(b, p),
        ],
        const SizedBox(height: 28),
        Text('So far', style: HuddleTheme.display(24)),
        const SizedBox(height: 8),
        for (final (t, what) in _timeline(b))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('${DateFormat('d MMM, HH:mm').format(t)}  $what', style: soft),
          ),
      ]),
    );
  }

  /// What I can do now, apart from checking proofs (those buttons sit on each proof).
  List<Widget> _actions(Bet b) {
    final role = myRole(b, _me);
    final out = <Widget>[];
    if (b.status == 'waiting' && b.pendingIds.contains(_me)) {
      out.add(Row(children: [
        Expanded(child: FilledButton(onPressed: _busy ? null : () => _run(() => _post('accept')), child: const Text('Accept'))),
        const SizedBox(width: 10),
        Expanded(child: OutlinedButton(onPressed: _busy ? null : () => _decline(b), child: const Text('Decline'))),
      ]));
    }
    final answered = b.answerOf(role) != null;
    if (canAskJudge(b, _me, DateTime.now())) {
      out.add(FilledButton(onPressed: _busy ? null : () => _askJudge(b), child: Text(b.judgeId == null ? 'Ask a judge' : 'Pick a new judge')));
    }
    if (canAnswer(b, _me)) {
      if (answered && !_changing) {
        final said = switch (b.answerOf(role)) { 'a' => _names(b.sideA), 'b' => _names(b.sideB), _ => 'even' };
        out.add(Row(children: [
          Expanded(child: Text('Your side said: $said', style: TextStyle(color: Palette.inkSoft))),
          Flexible(
            child: TextButton(onPressed: _busy ? null : () => setState(() => _changing = true), child: const Text('Change your answer')),
          ),
        ]));
      } else {
        out.add(_whoWon(b, b.answerOf(role)));
      }
    }
    if (role == 'judge' && b.status == 'disputed' && !answered) {
      out.add(TextButton(onPressed: _busy ? null : () => _decline(b), child: const Text("I can't judge this")));
    }
    if (owesProof(b, _me)) {
      out.add(FilledButton.icon(
        onPressed: _busy ? null : _postProof,
        icon: const Icon(Icons.add_a_photo_outlined),
        label: Text(_upload == null ? 'Post proof' : 'Uploading ${(_upload! * 100).round()}%'),
      ));
    }
    if (b.status == 'owed' && b.winnerIds.contains(_me)) {
      out.add(OutlinedButton(onPressed: _busy ? null : () => _letGo(b), child: const Text('Let it go')));
    }
    return [for (final w in out) Padding(padding: const EdgeInsets.only(bottom: 10), child: w)];
  }

  Widget _whoWon(Bet b, String? chosen) => Column(
        key: const ValueKey('who-won'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Who won?', style: HuddleTheme.display(24)),
          const SizedBox(height: 10),
          for (final (key, label) in [('a', _names(b.sideA)), ('b', _names(b.sideB)), ('even', 'Nobody, it was even')])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 52),
                  backgroundColor: chosen == key ? _amber : null,
                  foregroundColor: chosen == key ? _onAmber : null,
                ),
                onPressed: _busy ? null : () => _answer(b, key, label),
                child: Text(label, textAlign: TextAlign.center),
              ),
            ),
        ],
      );

  /// Each loser's newest proof; older ones were sent back.
  List<BetProof> _latestProofs(Bet b) {
    final byUser = <int, BetProof>{};
    for (final p in [...b.proofs]..sort((x, y) => x.id.compareTo(y.id))) {
      byUser[p.userId] = p;
    }
    return byUser.values.toList();
  }

  Widget _proof(Bet b, BetProof p) {
    final media = Media(
      id: p.id,
      userId: p.userId,
      day: dayKey(p.createdAt),
      kind: p.isVideo ? 'video' : 'photo',
      url: p.url,
      thumbUrl: p.thumbUrl ?? thumbFor(p.url, p.isVideo ? 'video' : 'photo'),
      caption: p.caption,
      createdAt: p.createdAt,
    );
    final state = switch (p.status) {
      'accepted' => 'Accepted ✓',
      'rejected' => p.note == null ? 'Sent back: not enough' : 'Sent back: ${p.note}',
      _ => 'Waiting for a check',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SizedBox.square(
            dimension: 104,
            child: MediaThumb(media, onTap: () => openMediaViewer(context, [media], 0, canDelete: false)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(Session.instance.nameOf(p.userId), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              if (p.caption != null) Text(p.caption!, maxLines: 3, overflow: TextOverflow.ellipsis),
              Text(state, style: TextStyle(color: Palette.inkSoft)),
            ]),
          ),
        ]),
        if (p.pending && canReview(b, _me)) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: FilledButton(onPressed: _busy ? null : () => _review(p, true), child: const Text('Accept proof', textAlign: TextAlign.center)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(onPressed: _busy ? null : () => _review(p, false), child: const Text('Not enough', textAlign: TextAlign.center)),
            ),
          ]),
        ],
      ]),
    );
  }

  List<(DateTime, String)> _timeline(Bet b) => [
        (b.createdAt, '${Session.instance.nameOf(b.creatorId)} placed the bet'),
        if (b.decidedAt != null) (b.decidedAt!, b.winnerIds.isEmpty ? 'It was even' : '${_names(b.winnerIds)} won'),
        for (final p in b.proofs) (p.createdAt, '${Session.instance.nameOf(p.userId)} posted proof'),
        if (b.doneAt != null && b.status == 'done') (b.doneAt!, b.proofs.any((p) => p.accepted) ? 'Dare done ✓' : 'Let off the dare'),
      ]..sort((x, y) => x.$1.compareTo(y.$1));
}

/// The two sides next to each other, with scores on challenge bets. The winning side turns amber.
class _Board extends StatelessWidget {
  final Bet b;
  const _Board(this.b);

  @override
  Widget build(BuildContext context) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.fromBorderSide(inkSide)),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _half('a', b.sideA, b.scoreA)),
            ColoredBox(color: Palette.ink, child: const SizedBox(width: 1.5)),
            Expanded(child: _half('b', b.sideB, b.scoreB)),
          ]),
        ),
      );

  Widget _half(String side, List<int> ids, num? score) {
    final won = b.winner == side;
    final fg = won ? _onAmber : Palette.ink;
    return Container(
      color: won ? _amber : Palette.paperDeep,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (b.isChallenge && score != null) ...[
            Text(scoreText(score), style: HuddleTheme.display(44, color: fg)),
            Text(scoreUnit(b), style: TextStyle(color: fg)),
            const SizedBox(height: 12),
          ],
          for (final id in ids)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Avatar(Session.instance.memberById(id), size: 32),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(Session.instance.nameOf(id),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
        ]),
        if (_status(side, ids) case final s?) Text(s, key: ValueKey('side-$side-status'), style: HuddleTheme.display(17, color: fg)),
      ]),
    );
  }

  /// One line for the whole side, naming people only when they stand differently.
  String? _status(String side, List<int> ids) {
    if (b.status == 'waiting') {
      final missing = ids.where(b.pendingIds.contains).toList();
      if (missing.isEmpty) return 'In';
      return missing.length == ids.length ? 'Not answered' : 'Waiting for ${_names(missing)}';
    }
    if (b.winner == 'even') return 'Even';
    if (b.winner == null) return null;
    if (b.winner == side) return 'Won';
    final owing = b.owingIds;
    final letOff = ids.where(b.letOffIds.contains).toList();
    final did = [for (final id in ids) if (!owing.contains(id) && !letOff.contains(id)) id];
    final groups = [
      (did, 'did the dare'),
      (letOff, letOff.length == 1 ? 'was let off' : 'were let off'),
      (owing, owing.length == 1 ? 'owes the dare' : 'owe the dare'),
    ].where((g) => g.$1.isNotEmpty).toList();
    if (groups.length > 1) return groups.map((g) => '${_names(g.$1)} ${g.$2}').join(' · ');
    return letOff.isNotEmpty ? 'Let off' : '${groups.single.$2[0].toUpperCase()}${groups.single.$2.substring(1)}';
  }
}
