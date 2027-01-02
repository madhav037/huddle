import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/features/bets/bet_model.dart';
import 'package:huddle/features/challenges/challenge_model.dart';

Challenge _c({String? place, double? lat, double? lng}) => Challenge.fromJson({
      'id': 1, 'owner_id': 1, 'title': 'Gym', 'goal_per_week': 3, 'my_status': 'owner',
      'start_day': '2027-01-01', 'end_day': '2027-01-31', 'place': place, 'place_lat': ?lat, 'place_lng': ?lng,
    });

void main() {
  test('spots links, with or without https, and leaves names alone', () {
    for (final s in [
      'https://maps.app.goo.gl/abc', 'HTTP://x.y/z', 'maps.app.goo.gl/abc', 'www.google.com/maps/place/Cult',
      'maps.apple.com/?ll=1,2', 'maps.apple/p/abc', 'Cult Fithttps://maps.app.goo.gl/abc',
    ]) {
      expect(looksLikeUrl(s), isTrue, reason: s);
    }
    for (final s in [null, '', 'Cult Fit', 'St. John\'s gym', 'Gold.Gym 24/7', 'Google maps office']) {
      expect(looksLikeUrl(s), isFalse, reason: '$s');
    }
  });

  test('a challenge from an older server has no pin; half a pin is no pin', () {
    expect(_c(place: 'Cult').pinned, isFalse);
    expect(_c(lat: 12.9).pinned, isFalse);
    expect(_c(lat: 12, lng: 77.5).pinned, isTrue);
  });

  test('the place label is never a link, and a pin without a name still has one', () {
    expect(placeLabel(_c()), isNull);
    expect(placeLabel(_c(place: 'Cult')), 'Cult');
    expect(placeLabel(_c(place: 'https://maps.app.goo.gl/abc')), 'Maps link', reason: 'an unread link is not a pin');
    expect(placeLabel(_c(place: 'https://maps.app.goo.gl/abc', lat: 12.9, lng: 77.5)), 'Pinned place');
    expect(placeLabel(_c(lat: 12.9, lng: 77.5)), 'Pinned place');
  });

  test('maps: the pin first, else the link, else nothing', () {
    final pin = placeMapUrl(_c(place: 'https://maps.app.goo.gl/abc', lat: 12.9, lng: 77.5))!;
    expect(pin.host, 'www.google.com');
    expect(pin.queryParameters['query'], '12.9,77.5');
    expect('${placeMapUrl(_c(place: 'https://maps.app.goo.gl/abc'))}', 'https://maps.app.goo.gl/abc');
    expect('${placeMapUrl(_c(place: 'maps.app.goo.gl/abc'))}', 'https://maps.app.goo.gl/abc');
    expect(placeMapUrl(_c(place: 'Cult')), isNull);
    expect(placeMapUrl(_c()), isNull);
  });

  test('scores: whole numbers without a decimal', () {
    expect([scoreText(3), scoreText(3.0), scoreText(5.5), scoreText(3.333)], ['3', '3', '5.5', '3.3']);
  });
}
