import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/session.dart';

List<int> _ids(dynamic l) => (l as List? ?? const []).map((e) => e as int).toList();
DateTime? _time(dynamic s) => s == null ? null : DateTime.parse(s as String).toLocal();

class BetProof {
  final int id, userId;
  final String url, kind, status; // kind: image | video; status: pending | accepted | rejected
  final String? thumbUrl, caption, note;
  final DateTime createdAt;
  const BetProof({
    required this.id,
    required this.userId,
    required this.url,
    required this.kind,
    required this.status,
    this.thumbUrl,
    this.caption,
    this.note,
    required this.createdAt,
  });

  factory BetProof.fromJson(Map<String, dynamic> j) => BetProof(
        id: j['id'] as int,
        userId: j['user_id'] as int,
        url: j['url'] as String,
        kind: j['kind'] as String,
        status: j['status'] as String,
        thumbUrl: j['thumb_url'] as String?,
        caption: j['caption'] as String?,
        note: j['note'] as String?,
        createdAt: _time(j['created_at'])!,
      );

  bool get isVideo => kind == 'video';
  bool get pending => status == 'pending';
  bool get accepted => status == 'accepted';
}

class Bet {
  final int id, creatorId;
  final int? challengeId, judgeId;
  final String title, dare;
  final String? challengeTitle, emoji;
  final DateTime? deadline, judgeSince, decidedAt, doneAt;
  final DateTime createdAt;
  final String decider; // auto | agree | judge
  final bool secret;
  final String status; // waiting | live | deciding | disputed | owed | even | done | off
  final List<int> sideA, sideB, pendingIds, letOffIds;
  final String? answerA, answerB, judgeAnswer, winner; // a | b | even
  final num? scoreA, scoreB; // averages per person, so not always whole
  final List<BetProof> proofs;

  const Bet({
    required this.id,
    required this.creatorId,
    this.challengeId,
    this.judgeId,
    required this.title,
    required this.dare,
    this.challengeTitle,
    this.emoji,
    this.deadline,
    this.judgeSince,
    this.decidedAt,
    this.doneAt,
    required this.createdAt,
    required this.decider,
    this.secret = false,
    required this.status,
    required this.sideA,
    required this.sideB,
    this.pendingIds = const [],
    this.letOffIds = const [],
    this.answerA,
    this.answerB,
    this.judgeAnswer,
    this.winner,
    this.scoreA,
    this.scoreB,
    this.proofs = const [],
  });

  factory Bet.fromJson(Map<String, dynamic> j) {
    final answers = j['answers'] as Map<String, dynamic>? ?? const {};
    return Bet(
      id: j['id'] as int,
      creatorId: j['creator_id'] as int,
      challengeId: j['challenge_id'] as int?,
      judgeId: j['judge_id'] as int?,
      title: j['title'] as String,
      dare: j['dare'] as String,
      challengeTitle: j['challenge_title'] as String?,
      emoji: j['emoji'] as String?,
      deadline: _time(j['deadline']),
      judgeSince: _time(j['judge_since']),
      decidedAt: _time(j['decided_at']),
      doneAt: _time(j['done_at']),
      createdAt: _time(j['created_at'])!,
      decider: j['decider'] as String,
      secret: j['secret'] as bool? ?? false,
      status: j['status'] as String,
      sideA: _ids(j['side_a']),
      sideB: _ids(j['side_b']),
      pendingIds: _ids(j['pending_ids']),
      letOffIds: _ids(j['let_off_ids']),
      answerA: answers['a'] as String?,
      answerB: answers['b'] as String?,
      judgeAnswer: j['judge_answer'] as String?,
      winner: j['winner'] as String?,
      scoreA: j['score_a'] as num?,
      scoreB: j['score_b'] as num?,
      proofs: (j['proofs'] as List? ?? const []).map((e) => BetProof.fromJson(e as Map<String, dynamic>)).toList(),
    );
  }

  /// A challenge bet keeps its own copy of the title, so it stays one after the challenge is deleted.
  bool get isChallenge => decider == 'auto';
  bool get deciding => status == 'deciding' || status == 'disputed';

  List<int> get winnerIds => switch (winner) { 'a' => sideA, 'b' => sideB, _ => const [] };
  List<int> get loserIds => switch (winner) { 'a' => sideB, 'b' => sideA, _ => const [] };

  /// Losers whose dare isn't settled yet.
  List<int> get owingIds => [
        for (final id in loserIds)
          if (!letOffIds.contains(id) && !proofs.any((p) => p.userId == id && p.accepted)) id,
      ];

  String? answerOf(String? role) => switch (role) { 'a' => answerA, 'b' => answerB, 'judge' => judgeAnswer, _ => null };
}

/// 'a', 'b' or 'judge'; null when [me] isn't in the bet.
String? myRole(Bet b, int me) => b.sideA.contains(me)
    ? 'a'
    : b.sideB.contains(me)
        ? 'b'
        : b.judgeId == me
            ? 'judge'
            : null;

/// I lost and have to post a proof now (none yet, or it was sent back).
bool owesProof(Bet b, int me) =>
    b.status == 'owed' && b.owingIds.contains(me) && !b.proofs.any((p) => p.userId == me && p.pending);

/// Winners and the judge check proofs.
bool canReview(Bet b, int me) => b.status == 'owed' && (b.winnerIds.contains(me) || b.judgeId == me);

/// I may say who won; a side can still change its answer, a judge can't.
bool canAnswer(Bet b, int me) => switch (myRole(b, me)) {
      'judge' => b.deciding && b.judgeAnswer == null,
      'a' || 'b' => b.deciding && b.decider == 'agree',
      _ => false,
    };

const _silentDays = Duration(days: 3);

/// Same rule as the server: a dispute without a judge, or three days without an answer since the
/// later of the deadline and the judge being set.
bool canAskJudge(Bet b, int me, DateTime now) {
  if (myRole(b, me) == null || !b.deciding) return false;
  if (b.status == 'disputed' && b.judgeId == null) return true;
  final since = [?b.deadline, ?b.judgeSince];
  return since.isNotEmpty && since.every((t) => !now.isBefore(t.add(_silentDays)));
}

bool needsMe(Bet b, int me) {
  final role = myRole(b, me);
  return switch (b.status) {
    'waiting' => b.pendingIds.contains(me),
    'deciding' => canAnswer(b, me) && b.answerOf(role) == null,
    'disputed' => role == 'judge' && b.judgeAnswer == null,
    'owed' => owesProof(b, me) || (canReview(b, me) && b.proofs.any((p) => p.pending)),
    _ => false,
  };
}

String scoreText(num n) => n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);

/// What a side's score counts: an average per person once a side has more than one.
String scoreUnit(Bet b) => b.sideA.length == 1 && b.sideB.length == 1 ? 'check-ins' : 'check-ins each';

/// "Riya", "Riya & Hemang", "Riya, Asha & Hemang".
String joinNames(Iterable<String> names) {
  final l = names.toList();
  if (l.length < 2) return l.join();
  return '${l.take(l.length - 1).join(', ')} & ${l.last}';
}

/// Where the bet stands, in words for [me].
String statusLine(Bet b, int me, String Function(int) nameOf, {DateTime? now}) {
  final role = myRole(b, me);
  switch (b.status) {
    case 'waiting':
      return 'Waiting for ${b.pendingIds.contains(me) ? 'you' : joinNames(b.pendingIds.map(nameOf))}';
    case 'live':
      final d = b.deadline;
      if (d == null) return 'Runs until the challenge ends';
      if (!(now ?? DateTime.now()).isBefore(d)) return "Time's up, getting the result";
      return 'Until ${DateFormat('EEE d MMM, HH:mm').format(d)}';
    case 'deciding' || 'disputed':
      if (b.judgeId != null) {
        return role == 'judge' ? 'You decide: who won?' : 'Waiting for ${nameOf(b.judgeId!)} to decide';
      }
      // The judge dropped out, or a side never answered: nobody has disagreed.
      if (b.status == 'disputed' && (b.decider != 'agree' || b.answerA == null || b.answerB == null)) return 'Needs a judge';
      if (b.status == 'disputed') return role == null ? "The two sides don't agree" : "You don't agree. Ask a judge?";
      if (role == null) return 'Waiting for both sides to say who won';
      return b.answerOf(role) == null ? 'Who won?' : 'Waiting for the other side';
    case 'owed':
      final checking = [for (final p in b.proofs) if (p.pending) p.userId];
      if (checking.contains(me)) return 'Your proof is being checked';
      if (checking.isNotEmpty && canReview(b, me)) return '${joinNames(checking.map(nameOf))} posted proof';
      final owing = b.owingIds;
      if (owing.contains(me)) return 'You owe: ${b.dare}';
      return '${joinNames(owing.map(nameOf))} ${owing.length == 1 ? 'owes' : 'owe'}'
          '${b.winnerIds.contains(me) ? ' you' : ''}: ${b.dare}';
    case 'even':
      return 'Even — nobody owes a dare';
    case 'done':
      return 'Done ✓';
    default:
      return 'Called off';
  }
}

/// Bets waiting on me, for the badge on the Crew tab.
final betsNeedingMe = ValueNotifier<int>(0);

Future<List<Bet>> fetchBets({int? challengeId}) async {
  final list = await Api.instance.get(challengeId == null ? '/bets' : '/bets?challenge_id=$challengeId') as List;
  final bets = list.map((j) => Bet.fromJson(j as Map<String, dynamic>)).toList();
  // One challenge's bets are only part of the count.
  if (challengeId == null) betsNeedingMe.value = bets.where((b) => needsMe(b, Session.instance.user?.id ?? -1)).length;
  return bets;
}
