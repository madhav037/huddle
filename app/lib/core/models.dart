// Mirrors docs/api.md. Keep field names in sync with the contract.
import 'package:flutter/material.dart';

import '../features/bets/bet_model.dart';

DateTime _dt(dynamic v) => DateTime.parse(v as String).toLocal();
DateTime? _dtOrNull(dynamic v) => v == null ? null : _dt(v);
String _iso(DateTime d) => d.toUtc().toIso8601String();
String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Color parseHex(String? hex, [Color fallback = const Color(0xFF888888)]) {
  if (hex == null || hex.length != 7 || !hex.startsWith('#')) return fallback;
  final v = int.tryParse(hex.substring(1), radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

String toHex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

class User {
  final int id;
  final String username;
  final String displayName;
  final String color;
  final String? avatarUrl;
  final String? birthday; // YYYY-MM-DD
  final bool isAdmin;
  final String? statusText;
  final DateTime? statusUntil;
  final String? syncVisibility; // only on /me
  final bool active;

  const User({
    required this.id,
    required this.username,
    required this.displayName,
    required this.color,
    this.avatarUrl,
    this.birthday,
    this.isAdmin = false,
    this.statusText,
    this.statusUntil,
    this.syncVisibility,
    this.active = true,
  });

  Color get colorValue => parseHex(color);

  /// Status only counts while status_until is in the future (or unset).
  String? get liveStatus =>
      statusText != null && (statusUntil == null || statusUntil!.isAfter(DateTime.now()))
          ? statusText
          : null;

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: j['id'] as int,
        username: j['username'] as String,
        displayName: (j['display_name'] ?? j['username']) as String,
        color: (j['color'] ?? '#888888') as String,
        avatarUrl: j['avatar_url'] as String?,
        birthday: j['birthday'] as String?,
        isAdmin: (j['is_admin'] ?? false) as bool,
        statusText: j['status_text'] as String?,
        statusUntil: _dtOrNull(j['status_until']),
        syncVisibility: j['sync_visibility'] as String?,
        active: (j['active'] ?? true) as bool,
      );
}

/// A group (docs/api.md "Groups"). [memberIds] are accepted members, never the owner.
class FriendList {
  final int id;
  final String name;
  final String? emoji;
  final List<int> memberIds;
  final int? ownerId;
  final bool secret;
  final List<int> pendingIds;
  final String myStatus; // owner | accepted | pending
  const FriendList({
    required this.id,
    required this.name,
    this.emoji,
    required this.memberIds,
    this.ownerId,
    this.secret = false,
    this.pendingIds = const [],
    this.myStatus = 'owner',
  });

  factory FriendList.fromJson(Map<String, dynamic> j) => FriendList(
        id: j['id'] as int,
        name: j['name'] as String,
        emoji: j['emoji'] as String?,
        memberIds: (j['member_ids'] as List? ?? []).cast<int>(),
        ownerId: j['owner_id'] as int?,
        secret: (j['secret'] ?? false) as bool,
        pendingIds: (j['pending_ids'] as List? ?? []).cast<int>(),
        myStatus: (j['my_status'] ?? 'owner') as String,
      );
}

class Attendee {
  final int userId;
  final String rsvp; // pending | going | maybe | declined
  const Attendee(this.userId, this.rsvp);
  factory Attendee.fromJson(Map<String, dynamic> j) => Attendee(j['user_id'] as int, j['rsvp'] as String);
}

class PollOption {
  final int id;
  final DateTime startsAt;
  final DateTime endsAt;
  final List<int> voteUserIds;
  const PollOption({required this.id, required this.startsAt, required this.endsAt, required this.voteUserIds});
  factory PollOption.fromJson(Map<String, dynamic> j) => PollOption(
        id: j['id'] as int,
        startsAt: _dt(j['starts_at']),
        endsAt: _dt(j['ends_at']),
        voteUserIds: (j['vote_user_ids'] as List? ?? []).cast<int>(),
      );
}

/// How an event repeats (docs/api.md). [until] is an inclusive local day.
class Repeat {
  final String freq; // daily | weekly | monthly | yearly
  final int interval; // 1..99
  final String? until; // YYYY-MM-DD
  const Repeat(this.freq, {this.interval = 1, this.until});

  static Repeat? fromJson(dynamic j) => j is Map<String, dynamic>
      ? Repeat(j['freq'] as String, interval: (j['interval'] ?? 1) as int, until: j['until'] as String?)
      : null;

  Map<String, dynamic> toJson() => {'freq': freq, 'interval': interval, 'until': until};
}

/// An event as the viewer is allowed to see it. When [busy] is true only
/// id/owner/time fields are set: the owner hid the details from this viewer.
class EventView {
  final int id;
  final int ownerId;
  final DateTime startsAt;
  final DateTime endsAt;
  final bool allDay;
  final bool busy;
  final String? title;
  final String? notes;
  final String? location;
  final String kind; // event | plan | trip
  final String source; // manual | device
  final String visibility; // everyone | lists | private
  final List<int> listIds;
  final List<Attendee> attendees;
  final String? color;
  final int mediaCount;
  final int commentCount;
  final String? coverUrl;
  final List<PollOption> pollOptions; // only on EventDetail
  final Repeat? repeat;
  final DateTime? seriesStart; // first occurrence's start; == startsAt unless repeating

  const EventView({
    required this.id,
    required this.ownerId,
    required this.startsAt,
    required this.endsAt,
    required this.allDay,
    required this.busy,
    this.title,
    this.notes,
    this.location,
    this.kind = 'event',
    this.source = 'manual',
    this.visibility = 'everyone',
    this.listIds = const [],
    this.attendees = const [],
    this.color,
    this.mediaCount = 0,
    this.commentCount = 0,
    this.coverUrl,
    this.pollOptions = const [],
    this.repeat,
    this.seriesStart,
  });

  factory EventView.fromJson(Map<String, dynamic> j) => EventView(
        id: j['id'] as int,
        ownerId: j['owner_id'] as int,
        startsAt: _dt(j['starts_at']),
        endsAt: _dt(j['ends_at']),
        allDay: (j['all_day'] ?? false) as bool,
        busy: (j['busy'] ?? false) as bool,
        title: j['title'] as String?,
        notes: j['notes'] as String?,
        location: j['location'] as String?,
        kind: (j['kind'] ?? 'event') as String,
        source: (j['source'] ?? 'manual') as String,
        visibility: (j['visibility'] ?? 'everyone') as String,
        listIds: (j['list_ids'] as List? ?? []).cast<int>(),
        attendees: (j['attendees'] as List? ?? [])
            .map((a) => Attendee.fromJson(a as Map<String, dynamic>))
            .toList(),
        color: j['color'] as String?,
        mediaCount: (j['media_count'] ?? 0) as int,
        commentCount: (j['comment_count'] ?? 0) as int,
        coverUrl: j['cover_url'] as String?,
        pollOptions: (j['poll_options'] as List? ?? [])
            .map((p) => PollOption.fromJson(p as Map<String, dynamic>))
            .toList(),
        repeat: Repeat.fromJson(j['repeat']),
        seriesStart: _dtOrNull(j['series_start']),
      );

  bool isAttendee(int userId) => attendees.any((a) => a.userId == userId);
  String? rsvpOf(int userId) {
    for (final a in attendees) {
      if (a.userId == userId) return a.rsvp;
    }
    return null;
  }
}

/// Body for POST/PATCH /events.
class EventDraft {
  String title;
  String? notes;
  String? location;
  DateTime startsAt;
  DateTime endsAt;
  bool allDay;
  String kind;
  String visibility;
  List<int> listIds;
  List<int> attendeeIds;
  String? color;
  Repeat? repeat;

  EventDraft({
    required this.title,
    required this.startsAt,
    required this.endsAt,
    this.notes,
    this.location,
    this.allDay = false,
    this.kind = 'event',
    this.visibility = 'everyone',
    List<int>? listIds,
    List<int>? attendeeIds,
    this.color,
    this.repeat,
  })  : listIds = listIds ?? [],
        attendeeIds = attendeeIds ?? [];

  factory EventDraft.fromEvent(EventView e) => EventDraft(
        title: e.title ?? '',
        notes: e.notes,
        location: e.location,
        startsAt: e.startsAt,
        endsAt: e.endsAt,
        allDay: e.allDay,
        kind: e.kind,
        visibility: e.visibility,
        listIds: [...e.listIds],
        attendeeIds: e.attendees.map((a) => a.userId).toList(),
        color: e.color,
        repeat: e.repeat,
      );

  Map<String, dynamic> toJson() => {
        'title': title,
        'notes': notes,
        'location': location,
        'starts_at': _iso(startsAt),
        'ends_at': _iso(endsAt),
        'all_day': allDay,
        'kind': kind,
        'visibility': visibility,
        'list_ids': listIds,
        'attendee_ids': attendeeIds,
        'color': color,
        'repeat': repeat?.toJson(),
      };
}

class Comment {
  final int id;
  final int userId;
  final String body;
  final DateTime createdAt;
  const Comment({required this.id, required this.userId, required this.body, required this.createdAt});
  factory Comment.fromJson(Map<String, dynamic> j) => Comment(
        id: j['id'] as int,
        userId: j['user_id'] as int,
        body: j['body'] as String,
        createdAt: _dt(j['created_at']),
      );
}

class Media {
  final int id;
  final int userId;
  final String day; // YYYY-MM-DD
  final int? eventId;
  final String kind; // photo | video
  final String url;
  final String? thumbUrl;
  final String? caption;
  final int? width;
  final int? height;
  final num? duration;
  final DateTime createdAt;

  const Media({
    required this.id,
    required this.userId,
    required this.day,
    this.eventId,
    required this.kind,
    required this.url,
    this.thumbUrl,
    this.caption,
    this.width,
    this.height,
    this.duration,
    required this.createdAt,
  });

  factory Media.fromJson(Map<String, dynamic> j) => Media(
        id: j['id'] as int,
        userId: j['user_id'] as int,
        day: j['day'] as String,
        eventId: j['event_id'] as int?,
        kind: j['kind'] as String,
        url: j['url'] as String,
        thumbUrl: j['thumb_url'] as String?,
        caption: j['caption'] as String?,
        width: j['width'] as int?,
        height: j['height'] as int?,
        duration: j['duration'] as num?,
        createdAt: _dt(j['created_at']),
      );
}

class Memory {
  final String day;
  final List<EventView> events;
  final List<Media> media;
  final List<Bet> bets; // finished that day
  const Memory({required this.day, required this.events, required this.media, this.bets = const []});
  factory Memory.fromJson(Map<String, dynamic> j) => Memory(
        day: j['day'] as String,
        events: (j['events'] as List? ?? [])
            .map((e) => EventView.fromJson(e as Map<String, dynamic>))
            .toList(),
        media: (j['media'] as List? ?? [])
            .map((m) => Media.fromJson(m as Map<String, dynamic>))
            .toList(),
        bets: (j['bets'] as List? ?? []).map((b) => Bet.fromJson(b as Map<String, dynamic>)).toList(),
      );
}
