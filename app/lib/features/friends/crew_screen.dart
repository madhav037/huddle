import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../bets/bet_model.dart';
import '../bets/bets_screen.dart';
import '../challenges/challenges_screen.dart';
import '../notify/notify_screen.dart';
import '../requests/feature_requests_screen.dart';
import 'admin_screen.dart';
import 'common.dart';
import 'groups.dart';
import 'list_editor.dart';

/// End of the status window for a preset: 'tonight' or 'weekend' (Sunday night).
DateTime statusExpiry(String preset, DateTime now) {
  final add = preset == 'weekend' ? (DateTime.sunday - now.weekday) % 7 : 0;
  return DateTime(now.year, now.month, now.day + add, 23, 59, 59);
}

/// Days until the next birthday (0 = today), from a YYYY-MM-DD string.
/// Feb 29 birthdays land on Mar 1 in non-leap years.
int? daysUntilBirthday(String? birthday, DateTime now) {
  final b = birthday == null ? null : DateTime.tryParse(birthday);
  if (b == null) return null;
  final today = DateTime(now.year, now.month, now.day);
  var next = DateTime(now.year, b.month, b.day);
  if (next.isBefore(today)) next = DateTime(now.year + 1, b.month, b.day);
  return next.difference(today).inHours ~/ 24; // inHours survives DST shifts
}

String? birthdayNote(String? birthday, DateTime now) {
  final d = daysUntilBirthday(birthday, now);
  if (d == null || d > 14) return null;
  return switch (d) { 0 => 'Birthday today', 1 => 'Birthday tomorrow', _ => 'Birthday in $d days' };
}

class CrewScreen extends StatefulWidget {
  const CrewScreen({super.key});
  @override
  State<CrewScreen> createState() => _CrewScreenState();
}

class _CrewScreenState extends State<CrewScreen> {
  late Future<List<FriendList>> _lists = _load();

  // iPhones get no push, so coming back to the app is when new bets show up.
  late final _lifecycle = AppLifecycleListener(onResume: () => fetchBets().ignore());

  @override
  void initState() {
    super.initState();
    _lifecycle; // starts listening
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<List<FriendList>> _load() {
    fetchBets().ignore(); // only for the badge; the Bets screen shows its own errors
    return loadGroups();
  }

  void _reloadLists() => setState(() => _lists = _load());

  Future<void> _refresh() async {
    _reloadLists();
    try {
      await Future.wait([Session.instance.refreshMembers(), _lists]);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _editList([FriendList? list]) async {
    if (await showListEditor(context, list)) _reloadLists();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Crew'), actions: const [MeAvatarButton(), SizedBox(width: 8)]),
      body: ListenableBuilder(
        listenable: Session.instance,
        builder: (context, _) {
          final me = Session.instance.user;
          final members = [...Session.instance.members]
            ..sort((a, b) => a.id == me?.id ? -1 : (b.id == me?.id ? 1 : a.displayName.compareTo(b.displayName)));
          final now = DateTime.now();
          return RefreshIndicator(
            color: Palette.ink,
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                FutureBuilder(
                  future: _lists,
                  builder: (context, snap) {
                    final invites = snap.hasData ? splitGroups(snap.data!).invites : const <FriendList>[];
                    if (invites.isEmpty) return const SizedBox.shrink();
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Group invites', style: HuddleTheme.display(24)),
                      const SizedBox(height: 10),
                      for (final g in invites) InviteCard(g, onDone: _reloadLists),
                      const SizedBox(height: 22),
                    ]);
                  },
                ),
                const _StatusCard(),
                const SizedBox(height: 20),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.local_fire_department_rounded),
                  title: Text('Challenges', style: HuddleTheme.display(24)),
                  subtitle: const Text('Gym streaks and goals with friends'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChallengesScreen())),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.handshake_rounded),
                  title: Text('Bets', style: HuddleTheme.display(24)),
                  subtitle: ValueListenableBuilder(
                    valueListenable: betsNeedingMe,
                    builder: (_, n, _) => n == 0
                        ? const Text('The loser does a dare')
                        : Text('$n waiting on you', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BetsScreen())),
                ),
                const SizedBox(height: 12),
                Text('Everyone', style: HuddleTheme.display(24)),
                const SizedBox(height: 8),
                if (members.isEmpty)
                  const EmptyNote('Just you so far', 'When the admin adds friends, they show up here.'),
                for (final m in members) _MemberRow(m, isMe: m.id == me?.id, note: birthdayNote(m.birthday, now)),
                const SizedBox(height: 32),
                Row(children: [
                  Expanded(child: Text('Your groups', style: HuddleTheme.display(24))),
                  TextButton.icon(
                    onPressed: () => _editList(),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('New group'),
                  ),
                ]),
                Text(
                  "Groups decide who sees an event's details and photos.",
                  style: TextStyle(color: Palette.inkSoft),
                ),
                const SizedBox(height: 8),
                FutureBuilder(
                  future: _lists,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: CircularProgressIndicator(color: Palette.ink)),
                      );
                    }
                    if (snap.hasError) {
                      return Row(children: [
                        Expanded(child: Text("Groups didn't load.", style: TextStyle(color: Palette.inkSoft))),
                        TextButton(onPressed: _reloadLists, child: const Text('Try again')),
                      ]);
                    }
                    final g = splitGroups(snap.data!);
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (g.owned.isEmpty)
                        const EmptyNote('No groups yet', 'Try "Udaipur trip" or "College".'),
                      for (final l in g.owned)
                        _GroupTile(
                          l,
                          subtitle: [...l.memberIds, ...l.pendingIds].isEmpty
                              ? 'Nobody yet'
                              : [
                                  ...l.memberIds.map(Session.instance.nameOf),
                                  if (l.pendingIds.isNotEmpty) '${l.pendingIds.length} invited',
                                ].join(', '),
                          onTap: () => _editList(l),
                        ),
                      const SizedBox(height: 24),
                      Text("Groups you're in", style: HuddleTheme.display(24)),
                      const SizedBox(height: 8),
                      if (g.joined.isEmpty)
                        const EmptyNote('None yet', 'When a friend invites you to a group and you accept, it shows up here.'),
                      for (final l in g.joined)
                        _GroupTile(
                          l,
                          subtitle: "${l.ownerId == null ? 'Someone' : Session.instance.nameOf(l.ownerId!)}'s group",
                          people: [?l.ownerId, ...l.memberIds],
                          onTap: () async {
                            if (await showGroupView(context, l)) _reloadLists();
                          },
                        ),
                    ]);
                  },
                ),
                if (Session.instance.isAdmin) ...[
                  const SizedBox(height: 32),
                  Text('Admin', style: HuddleTheme.display(24)),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminScreen())),
                    icon: const Icon(Icons.manage_accounts_outlined),
                    label: const Text('Add and manage people'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotifyScreen())),
                    icon: const Icon(Icons.campaign_outlined),
                    label: const Text('Send notifications'),
                  ),
                  const SizedBox(height: 10),
                  const FeatureRequestsRow(),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  final User user;
  final bool isMe;
  final String? note;
  const _MemberRow(this.user, {required this.isMe, this.note});

  @override
  Widget build(BuildContext context) {
    final status = user.liveStatus;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Avatar(user, size: 48),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(isMe ? '${user.displayName} (you)' : user.displayName,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            if (status != null)
              Text(status, style: const TextStyle(fontSize: 15))
            else
              Text('No status', style: TextStyle(color: Palette.inkSoft)),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  Icon(Icons.cake_outlined, size: 16, color: user.colorValue),
                  const SizedBox(width: 4),
                  Text(note!, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard();

  static const _presets = [
    ('Free tonight', 'tonight'),
    ('Free this weekend', 'weekend'),
    ('Busy week', 'weekend'),
  ];

  Future<void> _set(BuildContext context, String text, DateTime? until) async {
    try {
      await Session.instance.updateMe({
        'status_text': text.isEmpty ? null : text,
        'status_until': text.isEmpty ? null : until?.toUtc().toIso8601String(),
      });
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  Future<void> _openSheet(BuildContext context, {String text = '', String preset = 'tonight'}) async {
    final r = await showModalBottomSheet<(String, DateTime?)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _StatusSheet(text: text, preset: preset),
    );
    if (r != null && context.mounted) await _set(context, r.$1, r.$2);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Session.instance, builder: (context, _) => _card(context));

  Widget _card(BuildContext context) {
    final me = Session.instance.user;
    final status = me?.liveStatus;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Palette.paperDeep,
        borderRadius: BorderRadius.circular(20),
        border: Border.fromBorderSide(inkSide),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(status ?? "What's your week like?", style: HuddleTheme.display(22))),
          if (status != null)
            TextButton(onPressed: () => _set(context, '', null), child: const Text('Clear')),
        ]),
        if (status != null && me?.statusUntil != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Until ${DateFormat('EEE d MMM, HH:mm').format(me!.statusUntil!)}',
                style: TextStyle(color: Palette.inkSoft)),
          ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, preset) in _presets)
            ActionChip(
              label: Text(label),
              onPressed: () => _set(context, label, statusExpiry(preset, DateTime.now())),
            ),
          ActionChip(
            avatar: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Write your own'),
            onPressed: () => _openSheet(context, text: status ?? ''),
          ),
        ]),
      ]),
    );
  }
}

class _StatusSheet extends StatefulWidget {
  final String text;
  final String preset;
  const _StatusSheet({required this.text, required this.preset});
  @override
  State<_StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends State<_StatusSheet> {
  late final _ctrl = TextEditingController(text: widget.text);
  late String _preset = widget.preset; // tonight | weekend | custom
  DateTime? _custom;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 60)),
      initialDate: _custom ?? now,
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 23, minute: 59));
    if (!mounted) return;
    setState(() {
      _custom = DateTime(d.year, d.month, d.day, t?.hour ?? 23, t?.minute ?? 59);
      _preset = 'custom';
    });
  }

  @override
  Widget build(BuildContext context) {
    final until = _preset == 'custom' ? _custom : statusExpiry(_preset, DateTime.now());
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Your status', style: HuddleTheme.display(24)),
        const SizedBox(height: 14),
        TextField(
          controller: _ctrl,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(hintText: 'Free for coffee, at the beach…'),
        ),
        const Text('Until', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          ChoiceChip(
            label: const Text('Tonight'),
            selected: _preset == 'tonight',
            onSelected: (_) => setState(() => _preset = 'tonight'),
          ),
          ChoiceChip(
            label: const Text('This weekend'),
            selected: _preset == 'weekend',
            onSelected: (_) => setState(() => _preset = 'weekend'),
          ),
          ChoiceChip(
            label: Text(_custom == null ? 'Pick a time' : DateFormat('EEE d MMM, HH:mm').format(_custom!)),
            selected: _preset == 'custom',
            onSelected: (_) => _pickCustom(),
          ),
        ]),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.pop(context, (_ctrl.text.trim(), until)), // empty text clears
            child: const Text('Set status'),
          ),
        ),
      ]),
    );
  }
}

class _GroupTile extends StatelessWidget {
  final FriendList l;
  final String subtitle;
  final List<int>? people;
  final VoidCallback onTap;
  const _GroupTile(this.l, {required this.subtitle, this.people, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            GroupBadge(l),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                    child: Text(l.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  ),
                  if (l.secret) ...[const SizedBox(width: 8), const SecretTag()],
                ]),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Palette.inkSoft)),
                if (people != null && people!.isNotEmpty) ...[const SizedBox(height: 6), AvatarRow(people!)],
              ]),
            ),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      );
}
