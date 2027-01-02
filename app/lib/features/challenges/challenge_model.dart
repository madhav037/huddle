import 'package:flutter/foundation.dart';

import '../calendar/calendar_math.dart';

/// "YYYY-MM-DD" <-> local date-only DateTime.
DateTime parseDay(String s) => DateTime.parse(s); // local midnight
String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

List<int> _ids(dynamic l) => (l as List).map((e) => e as int).toList();

class Challenge {
  final int id, ownerId, goalPerWeek;
  final String title;
  final String? emoji, place, reward;
  final String startDay, endDay;
  final List<int> memberIds, pendingIds;
  final bool locationCheck; // check-ins only count at the pin, or at each person's own spot when there is none
  final double? placeLat, placeLng; // one place for everyone
  final String myStatus; // owner | accepted | pending

  const Challenge({
    required this.id,
    required this.ownerId,
    required this.title,
    this.emoji,
    this.place,
    this.reward,
    required this.goalPerWeek,
    required this.startDay,
    required this.endDay,
    this.memberIds = const [],
    this.pendingIds = const [],
    this.locationCheck = false,
    this.placeLat,
    this.placeLng,
    required this.myStatus,
  });

  factory Challenge.fromJson(Map<String, dynamic> j) => Challenge(
        id: j['id'] as int,
        ownerId: j['owner_id'] as int,
        title: j['title'] as String,
        emoji: j['emoji'] as String?,
        place: j['place'] as String?,
        reward: j['reward'] as String?,
        goalPerWeek: j['goal_per_week'] as int,
        startDay: j['start_day'] as String,
        endDay: j['end_day'] as String,
        memberIds: _ids(j['member_ids'] ?? []),
        pendingIds: _ids(j['pending_ids'] ?? []),
        locationCheck: j['location_check'] as bool? ?? false,
        placeLat: (j['place_lat'] as num?)?.toDouble(),
        placeLng: (j['place_lng'] as num?)?.toDouble(),
        myStatus: j['my_status'] as String,
      );

  bool get pending => myStatus == 'pending';
  bool get isOwner => myStatus == 'owner';
  bool get pinned => placeLat != null && placeLng != null;

  /// Owner first, then accepted members.
  List<int> get participants => [ownerId, ...memberIds];

  DateTime get start => parseDay(startDay);
  DateTime get end => parseDay(endDay);
}

final _link = RegExp(r'https?://\S+|\b(?:www\.|maps\.app\.goo\.gl/|goo\.gl/maps|maps\.apple(?:\.com)?/|maps\.google\.|google\.[a-z.]+/maps)\S*',
    caseSensitive: false);

/// The link inside [s]: Maps shares "Cult Fit https://...", and links typed by hand may miss the https.
String? linkIn(String? s) => s == null ? null : _link.stringMatch(s);
bool looksLikeUrl(String? s) => linkIn(s) != null;

const pinnedPlace = 'Pinned place'; // the server uses the same words when a link has no name

/// The challenge's place as text, never a raw link. Null when it has none.
/// An old link that was never read into a pin is only a link: it says so, and opens when tapped.
String? placeLabel(Challenge c) =>
    c.place == null ? (c.pinned ? pinnedPlace : null) : (looksLikeUrl(c.place) ? (c.pinned ? pinnedPlace : mapsLink) : c.place);

const mapsLink = 'Maps link';

/// An owner's challenge whose place is still just a link: check-ins can't be checked against it until it is pinned.
bool needsPin(Challenge c) => c.isOwner && c.locationCheck && !c.pinned && looksLikeUrl(c.place);

/// [label] inside a sentence: "I'm at the pinned place".
String placeWords(String? label) => label == mapsLink ? 'your spot' : label == null || label == pinnedPlace ? 'the pinned place' : label;

Uri mapUrlAt(double lat, double lng) => Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': '$lat,$lng'});

/// Opens the place in Maps: the pin, else the link an older app saved as the place.
Uri? placeMapUrl(Challenge c) {
  if (c.pinned) return mapUrlAt(c.placeLat!, c.placeLng!);
  final link = linkIn(c.place);
  return link == null ? null : Uri.tryParse(link.toLowerCase().startsWith('http') ? link : 'https://$link');
}

class Checkin {
  final int userId;
  final String day;
  final int? minutes;
  final bool verified; // passed the location check
  const Checkin({required this.userId, required this.day, this.minutes, this.verified = false});
  factory Checkin.fromJson(Map<String, dynamic> j) =>
      Checkin(
        userId: j['user_id'] as int,
        day: j['day'] as String,
        minutes: j['minutes'] as int?,
        verified: j['verified'] as bool? ?? false,
      );
}

class ChallengePhoto {
  final int id, userId;
  final String url;
  final String? thumbUrl, caption;
  final DateTime? createdAt;
  const ChallengePhoto({required this.id, required this.userId, required this.url, this.thumbUrl, this.caption, this.createdAt});
  factory ChallengePhoto.fromJson(Map<String, dynamic> j) => ChallengePhoto(
        id: j['id'] as int,
        userId: j['user_id'] as int,
        url: j['url'] as String,
        thumbUrl: j['thumb_url'] as String?,
        caption: j['caption'] as String?,
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '')?.toLocal(),
      );
}

/// Where someone checks in (their own gym), in a challenge with the location check on.
class Spot {
  final int userId;
  final String name, activeFrom;
  final double lat, lng;
  const Spot({required this.userId, required this.name, required this.lat, required this.lng, required this.activeFrom});
  factory Spot.fromJson(Map<String, dynamic> j) => Spot(
        userId: j['user_id'] as int,
        name: j['name'] as String,
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        activeFrom: j['active_from'] as String,
      );

  /// A changed spot only counts from the next day.
  bool activeOn(DateTime day) => activeFrom.compareTo(dayKey(day)) <= 0;

  Uri get mapUrl => mapUrlAt(lat, lng);
  bool get hasName => !looksLikeUrl(name); // some were saved with a link as the name
}

class ChallengeDetail {
  final Challenge challenge;
  final List<Checkin> checkins;
  final List<ChallengePhoto> photos;
  final List<Spot> spots;
  const ChallengeDetail(this.challenge, this.checkins, this.photos, [this.spots = const []]);

  factory ChallengeDetail.fromJson(Map<String, dynamic> j) => ChallengeDetail(
        Challenge.fromJson(j),
        (j['checkins'] as List).map((e) => Checkin.fromJson(e as Map<String, dynamic>)).toList(),
        (j['photos'] as List).map((e) => ChallengePhoto.fromJson(e as Map<String, dynamic>)).toList(),
        (j['spots'] as List? ?? const []).map((e) => Spot.fromJson(e as Map<String, dynamic>)).toList(),
      );

  /// Days that count but weren't location-checked. Empty in a challenge that never used the check.
  Set<String> unverifiedDaysOf(int userId) {
    if (!challenge.locationCheck && !checkins.any((k) => k.verified)) return const {};
    return {for (final k in checkins) if (k.userId == userId && !k.verified) k.day};
  }

  Spot? spotOf(int userId) => spots.where((s) => s.userId == userId).firstOrNull;

  Set<String> daysOf(int userId) => {for (final k in checkins) if (k.userId == userId) k.day};
}

/// A check-in on the calendar ("Gym ✓"), from GET /challenges/days.
class ChallengeDay {
  final int challengeId;
  final String title;
  final String? emoji;
  final DateTime day;
  final bool unverified; // not location-checked, in a challenge that uses the check
  const ChallengeDay(this.challengeId, this.title, this.emoji, this.day, {this.unverified = false});
  factory ChallengeDay.fromJson(Map<String, dynamic> j) =>
      ChallengeDay(j['challenge_id'] as int, j['title'] as String, j['emoji'] as String?, parseDay(j['day'] as String),
          unverified: j['unverified'] as bool? ?? false);
}

/// One Monday-to-Sunday week clipped to the challenge period.
class WeekResult {
  final DateTime monday;
  final int possible; // days of this week inside the period
  final int target; // min(goal, possible): a 2-day first week can't need 5
  final int done;
  const WeekResult(this.monday, this.possible, this.target, this.done);
  bool get hit => done >= target;
}

DateTime mondayOf(DateTime d) => addDays(dateOnly(d), -(d.weekday - 1));

/// Weeks of the challenge up to [today] (the current week included), with how many days [days] covers.
List<WeekResult> weekResults(Challenge c, Set<String> days, DateTime today) {
  final first = c.start, last = c.end;
  final stop = today.isBefore(last) ? dateOnly(today) : last;
  final out = <WeekResult>[];
  for (var m = mondayOf(first); !m.isAfter(stop); m = addDays(m, 7)) {
    final from = m.isBefore(first) ? first : m;
    final wkEnd = addDays(m, 6);
    final to = wkEnd.isAfter(last) ? last : wkEnd;
    var possible = 0, done = 0;
    for (var d = from; !d.isAfter(to); d = addDays(d, 1)) {
      possible++;
      if (days.contains(dayKey(d))) done++;
    }
    out.add(WeekResult(m, possible, possible < c.goalPerWeek ? possible : c.goalPerWeek, done));
  }
  return out;
}

class Progress {
  final int total; // check-in days
  final int weeksHit, weeksTotal;
  final int streak; // consecutive weeks hit, counting back; the running week only counts once hit
  const Progress(this.total, this.weeksHit, this.weeksTotal, this.streak);

  /// Met the goal in every week so far.
  bool get perfect => weeksTotal > 0 && weeksHit == weeksTotal;
}

Progress progressOf(Challenge c, Set<String> days, DateTime today) {
  final weeks = weekResults(c, days, today);
  final t = dateOnly(today);
  // The running week is still open: it only counts once hit, so it never breaks the streak early.
  final closed = [for (final w in weeks) if (w.hit || addDays(w.monday, 6).isBefore(t) || t.isAfter(c.end)) w];
  var streak = 0;
  for (final w in closed.reversed) {
    if (!w.hit) break;
    streak++;
  }
  final inPeriod = days.where((d) => d.compareTo(c.startDay) >= 0 && d.compareTo(c.endDay) <= 0).length;
  return Progress(inPeriod, closed.where((w) => w.hit).length, closed.length, streak);
}

bool challengeOver(Challenge c, DateTime today) => dateOnly(today).isAfter(c.end);

/// Participants who hit the goal every week, once the challenge is over. Empty while running.
List<int> winners(ChallengeDetail d, DateTime today) {
  final c = d.challenge;
  if (!challengeOver(c, today)) return const [];
  return [for (final id in c.participants) if (progressOf(c, d.daysOf(id), today).perfect) id];
}

/// My check-ins around today, shown on the calendar. Loaded by the calendar screen.
final myChallengeDays = ValueNotifier<List<ChallengeDay>>(const []);
