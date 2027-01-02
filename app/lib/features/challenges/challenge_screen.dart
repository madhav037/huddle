import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../bets/bet_model.dart';
import '../bets/bets_screen.dart';
import '../bets/new_bet_sheet.dart';
import '../calendar/calendar_math.dart';
import '../friends/common.dart' hide onColor;
import '../media/upload.dart';
import 'challenge_model.dart';
import 'challenges_screen.dart';
import 'here.dart';

const _amber = Color(0xFFF2A541); // same amber as the + button and widget

class ChallengeScreen extends StatefulWidget {
  final int id;
  final ImagePicker? picker; // replaceable in tests
  const ChallengeScreen(this.id, {super.key, this.picker});
  @override
  State<ChallengeScreen> createState() => _ChallengeScreenState();
}

class _ChallengeScreenState extends State<ChallengeScreen> {
  late Future<ChallengeDetail> _future = _load();
  late Future<List<Bet>> _bets = fetchBets(challengeId: widget.id)..ignore(); // shown only once the challenge has loaded
  bool _busy = false, _uploading = false;

  Future<ChallengeDetail> _load() async =>
      ChallengeDetail.fromJson(await Api.instance.get('/challenges/${widget.id}') as Map<String, dynamic>);

  void _reload() => setState(() {
        _future = _load();
        _bets = fetchBets(challengeId: widget.id)..ignore();
      });

  Future<void> _placeBet(Challenge c) async {
    if (await showNewBetSheet(context, challenge: c) != null && mounted) _reload();
  }

  Future<void> _run(Future<void> Function() action, {bool pop = false}) async {
    setState(() => _busy = true);
    try {
      await action();
      bumpChallenges();
      if (!mounted) return;
      pop ? Navigator.pop(context) : _reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkIn(DateTime day, {int? minutes}) => _run(() async {
        await Api.instance.post('/challenges/${widget.id}/checkins', {'day': dayKey(day), 'minutes': ?minutes});
      });

  /// Location-checked: the server compares where I am with my spot. No day: it only takes today.
  Future<void> _checkInHere() => _run(() async {
        await Api.instance.post('/challenges/${widget.id}/checkins', await whereAmI());
      });

  Future<void> _saveSpot(Challenge c, Spot? old) async {
    final known = [?old?.name, ?c.place].where((n) => !looksLikeUrl(n)).firstOrNull;
    final name = await showDialog<String>(context: context, builder: (_) => SpotDialog(initial: known, changing: old != null));
    if (name == null) return;
    await _run(() async {
      await Api.instance.post('/challenges/${widget.id}/spot', {'name': name, ...await whereAmI()});
    });
  }

  Future<void> _pickPastDay(Challenge c) async {
    final today = dateOnly(DateTime.now());
    final last = c.end.isBefore(today) ? c.end : today;
    final d = await showDatePicker(context: context, initialDate: last, firstDate: c.start, lastDate: last);
    if (d != null) await _checkIn(d);
  }

  /// Camera: take one and it uploads straight away. Gallery: pick an existing one.
  Future<void> _addPhoto(ImageSource source) async {
    final XFile? file;
    try {
      file = await (widget.picker ?? ImagePicker()).pickImage(source: source, imageQuality: 85, maxWidth: 2000);
    } catch (_) {
      if (mounted) toast(context, "Couldn't open that. Check the app's camera and photo permissions.");
      return;
    }
    if (file == null || !mounted) return;
    final picked = file;
    setState(() => _uploading = true);
    await _run(() async {
      final Map<String, dynamic> cloud;
      try {
        cloud = await uploadToCloudinary(picked, 'image');
      } on ApiException {
        rethrow;
      } catch (_) {
        throw ApiException(0, "The photo didn't upload. Check your connection and try again.");
      }
      final url = cloud['secure_url'] as String;
      await Api.instance.post('/challenges/${widget.id}/photos',
          {'url': url, 'thumb_url': thumbFor(url, 'photo'), 'public_id': cloud['public_id']});
    });
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _confirm(String title, String body, String yes, Future<void> Function() action, {bool pop = false}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
        ],
      ),
    );
    if (ok == true) await _run(action, pop: pop);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _future,
      builder: (context, snap) {
        final d = snap.data;
        return Scaffold(
          appBar: AppBar(title: Text(d?.challenge.title ?? 'Challenge', overflow: TextOverflow.ellipsis), actions: [
            if (d != null && d.challenge.isOwner)
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  if (await showChallengeEditor(context, d.challenge) == true) _reload();
                },
              ),
            if (d != null && !d.challenge.pending)
              PopupMenuButton<String>(
                onSelected: (v) {
                  final c = d.challenge;
                  if (v == 'delete') {
                    _confirm('Delete challenge?', 'It is removed for everyone, with all check-ins and photos.', 'Delete',
                        () => Api.instance.delete('/challenges/${c.id}'), pop: true);
                  } else {
                    _confirm('Leave challenge?', 'Your check-ins and photos are removed.', 'Leave',
                        () => Api.instance.post('/challenges/${c.id}/leave'), pop: true);
                  }
                },
                itemBuilder: (_) => [
                  if (d.challenge.isOwner) const PopupMenuItem(value: 'delete', child: Text('Delete challenge'))
                  else const PopupMenuItem(value: 'leave', child: Text('Leave challenge')),
                ],
              ),
          ]),
          body: snap.connectionState != ConnectionState.done
              ? const Center(child: Waiting())
              : snap.hasError
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(snap.error is ApiException ? (snap.error as ApiException).message : "This didn't load.",
                            style: TextStyle(color: Palette.inkSoft)),
                        TextButton(onPressed: _reload, child: const Text('Try again')),
                      ]),
                    )
                  : _body(d!),
        );
      },
    );
  }

  Widget _body(ChallengeDetail d) {
    final c = d.challenge;
    final today = dateOnly(DateTime.now());
    final me = Session.instance.user?.id ?? -1;
    final over = challengeOver(c, today);
    final started = !c.start.isAfter(today);
    final wentToday = d.daysOf(me).contains(dayKey(today));
    final won = winners(d, today);
    final spot = d.spotOf(me);
    final place = placeLabel(c);
    final f = DateFormat('d MMM yyyy');
    return RefreshIndicator(
      color: Palette.ink,
      onRefresh: () async {
        _reload();
        await _future.catchError((_) => d);
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
        Text('${c.emoji ?? '🎯'}  ${c.title}', style: HuddleTheme.display(28)),
        const SizedBox(height: 4),
        Text(
          [
            '${c.goalPerWeek} day${c.goalPerWeek == 1 ? '' : 's'} a week',
            '${f.format(c.start)} – ${f.format(c.end)}',
            if (c.locationCheck) 'location check',
          ].join(' · '),
          style: TextStyle(color: Palette.inkSoft, fontSize: 15),
        ),
        if (place != null) Align(alignment: Alignment.centerLeft, child: PlaceLine(place, placeMapUrl(c))),
        if (needsPin(c)) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            decoration: BoxDecoration(color: Palette.paperDeep, borderRadius: BorderRadius.circular(12), border: Border.fromBorderSide(inkSide)),
            child: Row(children: [
              Expanded(
                child: Text("This place is only a link, so everyone checks in at their own spot. Pin it to make everyone check in there.",
                    style: TextStyle(color: Palette.inkSoft)),
              ),
              TextButton(
                onPressed: () async {
                  if (await showChallengeEditor(context, c) == true) _reload();
                },
                child: const Text('Pin it'),
              ),
            ]),
          ),
        ],
        if (c.reward != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _amber,
              borderRadius: BorderRadius.circular(12),
              border: Border.fromBorderSide(inkSide),
            ),
            child: Row(children: [
              Icon(Icons.emoji_events_rounded, color: onColor(_amber)),
              const SizedBox(width: 10),
              Expanded(child: Text(c.reward!, style: TextStyle(color: onColor(_amber), fontWeight: FontWeight.w700))),
            ]),
          ),
        ],
        if (over) ...[
          const SizedBox(height: 12),
          Text(
            won.isEmpty
                ? 'Finished. Nobody hit the goal every week.'
                : 'Finished. ${won.map(Session.instance.nameOf).join(', ')} hit the goal every week.',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
        ],
        const SizedBox(height: 18),
        if (c.pending)
          EmptyNote('You are invited',
              'Join from the Challenges list to see check-ins and photos.${!c.locationCheck ? '' : c.pinned ? ' You can only check in at ${placeWords(place)}, on the day.' : ' You save your own spot, which the others can see, and can only check in there.'}')
        else ...[
          if (!over && c.locationCheck)
            _SpotCheckIn(
              pinnedAt: c.pinned ? placeWords(place) : null,
              spot: spot,
              started: started,
              // A day marked while the check was off can still be verified today.
              wentToday: wentToday && !d.unverifiedDaysOf(me).contains(dayKey(today)),
              busy: _busy,
              today: today,
              onCheckIn: _checkInHere,
              onSaveSpot: () => _saveSpot(c, spot),
            ),
          if (!over && started && !c.locationCheck)
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => _checkIn(today),
                  icon: Icon(wentToday ? Icons.check_circle_rounded : Icons.fitness_center_rounded),
                  label: Text(wentToday ? 'Checked in today' : 'I did it today'),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: _busy ? null : () => _pickPastDay(c), child: const Text('Other day')),
            ])
          else if (!over && !started)
            Text('Starts ${f.format(c.start)}.', style: TextStyle(color: Palette.inkSoft)),
          // The server takes check-ins until the end of the day after the last one.
          if (over && !c.locationCheck && !today.isAfter(addDays(c.end, 1)))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: _busy ? null : () => _pickPastDay(c), child: const Text('Log a day you missed')),
            ),
          if (wentToday && !over)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy ? null : () => _confirm('Undo today?', 'Remove your check-in for today.', 'Undo',
                    () => Api.instance.delete('/challenges/${c.id}/checkins/${dayKey(today)}')),
                child: const Text('Undo today'),
              ),
            ),
          const SizedBox(height: 18),
          for (final id in c.participants) _PersonProgress(c, id, d.daysOf(id), today, c.locationCheck && !c.pinned ? d.spotOf(id) : null, d.unverifiedDaysOf(id)),
          if (c.pendingIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Invited: ${c.pendingIds.map(Session.instance.nameOf).join(', ')}', style: TextStyle(color: Palette.inkSoft)),
            ),
          const SizedBox(height: 24),
          Row(children: [
            Expanded(child: Text('Bets', style: HuddleTheme.display(24))),
            if (canBetOn(c, today))
              TextButton.icon(onPressed: () => _placeBet(c), icon: const Icon(Icons.add_rounded), label: const Text('Place a bet')),
          ]),
          const SizedBox(height: 8),
          FutureBuilder(
            future: _bets,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const SizedBox(height: 24);
              if (snap.hasError) return Text("Bets didn't load. Pull down to try again.", style: TextStyle(color: Palette.inkSoft));
              if (snap.data!.isEmpty) return Text('No bets on this one yet.', style: TextStyle(color: Palette.inkSoft));
              return Column(children: [for (final b in snap.data!) BetCard(b, onClosed: () { if (mounted) _reload(); })]);
            },
          ),
          const SizedBox(height: 24),
          Text('Photos', style: HuddleTheme.display(24)),
          Text('Only people in this challenge see them.', style: TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => _addPhoto(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Camera'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _addPhoto(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Gallery'),
            ),
          ]),
          if (_uploading)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Uploading your photo…', style: TextStyle(color: Palette.inkSoft)),
            ),
          const SizedBox(height: 12),
          if (d.photos.isEmpty)
            const EmptyNote('No photos yet', 'Gym selfies welcome.')
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final p in d.photos) _PhotoTile(p, canDelete: p.userId == me || c.isOwner, onDelete: () {
                _confirm('Delete photo?', 'It is removed for everyone in the challenge.', 'Delete',
                    () => Api.instance.delete('/challenges/${c.id}/photos/${p.id}'));
              }),
            ]),
        ],
      ]),
    );
  }
}

/// Check-in button for a location-checked challenge: at the one pinned place, or at my own spot once I saved it.
class _SpotCheckIn extends StatelessWidget {
  final String? pinnedAt; // everyone's place; null when each person has their own spot
  final Spot? spot;
  final bool started, wentToday, busy;
  final DateTime today;
  final VoidCallback onCheckIn, onSaveSpot;
  const _SpotCheckIn({
    required this.pinnedAt,
    required this.spot,
    required this.started,
    required this.wentToday,
    required this.busy,
    required this.today,
    required this.onCheckIn,
    required this.onSaveSpot,
  });

  @override
  Widget build(BuildContext context) {
    final s = spot;
    final soft = TextStyle(color: Palette.inkSoft);
    if (pinnedAt == null && s == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text("Save your spot while you're there. After that you can only check in at that spot.", style: soft),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: busy ? null : onSaveSpot,
          icon: const Icon(Icons.add_location_alt_outlined),
          label: Text(busy ? 'Finding you…' : "I'm there, save my spot"),
        ),
        const SizedBox(height: 8),
      ]);
    }
    final active = pinnedAt != null || s!.activeOn(today);
    final name = pinnedAt ?? (s!.hasName ? s.name : null);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (started)
        FilledButton.icon(
          onPressed: busy || wentToday || !active ? null : onCheckIn,
          icon: Icon(wentToday ? Icons.check_circle_rounded : Icons.where_to_vote_outlined),
          label: Text(
            wentToday ? 'Checked in today' : (busy ? 'Finding you…' : "I'm at ${name ?? 'my spot'}"),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      const SizedBox(height: 4),
      if (pinnedAt != null)
        Text('Works within about 100 m of $pinnedAt.', style: soft)
      else
        Row(children: [
          Expanded(child: Text(active ? 'Only works near ${name ?? 'your spot'}.' : 'Your new spot counts from tomorrow.', style: soft)),
          TextButton(onPressed: busy ? null : onSaveSpot, child: const Text('Change spot')),
        ]),
    ]);
  }
}

class _PhotoTile extends StatelessWidget {
  final ChallengePhoto p;
  final bool canDelete;
  final VoidCallback onDelete;
  const _PhotoTile(this.p, {required this.canDelete, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Photo by ${Session.instance.nameOf(p.userId)}${p.caption == null ? '' : ', ${p.caption}'}',
      child: InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => _PhotoDialog(p),
        ),
        onLongPress: canDelete ? onDelete : null,
        child: SizedBox(
          width: 104,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 104,
                height: 104,
                child: Image.network(p.thumbUrl ?? p.url, fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(color: Palette.paperDeep, child: const Icon(Icons.broken_image_outlined))),
              ),
            ),
            const SizedBox(height: 4),
            ExcludeSemantics(
              // already in the label above
              child: Row(children: [
                Avatar(Session.instance.memberById(p.userId), size: 18),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    Session.instance.nameOf(p.userId),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The full photo, with who added it and when.
class _PhotoDialog extends StatelessWidget {
  final ChallengePhoto p;
  const _PhotoDialog(this.p);

  @override
  Widget build(BuildContext context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Avatar(Session.instance.memberById(p.userId), size: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Added by ${Session.instance.nameOf(p.userId)}',
                      overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (p.createdAt case final at?)
                    Text(DateFormat('d MMM yyyy, HH:mm').format(at), style: TextStyle(color: Palette.inkSoft)),
                ]),
              ),
              IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ]),
          ),
          Flexible(
            child: InteractiveViewer(
              child: Image.network(p.url,
                  errorBuilder: (_, _, _) => const Padding(padding: EdgeInsets.all(24), child: Text("Couldn't load the photo."))),
            ),
          ),
          if (p.caption case final c?) Padding(padding: const EdgeInsets.all(12), child: Text(c)),
        ]),
      );
}

/// One person's row: name, stats and a GitHub-style grid (a column per week, Monday at the top).
class _PersonProgress extends StatelessWidget {
  final Challenge c;
  final int userId;
  final Set<String> days;
  final DateTime today;
  final Spot? spot;
  final Set<String> unverified;
  const _PersonProgress(this.c, this.userId, this.days, this.today, this.spot, this.unverified);

  @override
  Widget build(BuildContext context) {
    final p = progressOf(c, days, today);
    final color = Session.instance.colorOf(userId);
    final firstMon = mondayOf(c.start);
    final weeks = mondayOf(c.end).difference(firstMon).inDays ~/ 7 + 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(Session.instance.memberById(userId), size: 30),
          const SizedBox(width: 10),
          Expanded(child: Text(Session.instance.nameOf(userId), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
        ]),
        if (spot case final s?)
          PlaceLine(s.hasName ? s.name : (userId == Session.instance.user?.id ? 'Your spot' : 'Their spot'), s.mapUrl),
        const SizedBox(height: 6),
        Wrap(spacing: 14, children: [
          Text('${p.total} day${p.total == 1 ? '' : 's'}'),
          Text('${p.weeksHit}/${p.weeksTotal} weeks on target'),
          if (p.streak > 1) Text('${p.streak}-week streak', style: const TextStyle(fontWeight: FontWeight.w700)),
          if (unverified.isNotEmpty)
            Text('${unverified.length} not location-checked (faded)', style: TextStyle(color: Palette.inkSoft)),
        ]),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Semantics(
            label: '${Session.instance.nameOf(userId)}: ${p.total} check-ins',
            excludeSemantics: true,
            child: Row(children: [
              for (var w = 0; w < weeks; w++)
                Column(children: [
                  for (var i = 0; i < 7; i++) _cell(addDays(firstMon, w * 7 + i), color),
                ]),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _cell(DateTime d, Color color) {
    final inPeriod = !d.isBefore(c.start) && !d.isAfter(c.end);
    final went = days.contains(dayKey(d));
    final missed = inPeriod && !went && d.isBefore(today);
    return Container(
      width: 15,
      height: 15,
      margin: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        color: went ? (unverified.contains(dayKey(d)) ? color.withValues(alpha: 0.35) : color) : (inPeriod ? Palette.paperDeep : Colors.transparent),
        borderRadius: BorderRadius.circular(3),
        border: inPeriod ? Border.all(color: went ? Palette.ink : (missed ? Palette.line : Palette.ink.withValues(alpha: 0.35)), width: went ? 1.2 : 1) : null,
      ),
    );
  }
}
