import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:huddle/core/session.dart';
import 'package:huddle/features/calendar/calendar_math.dart';
import 'package:huddle/features/challenges/challenge_model.dart';
import 'package:huddle/features/challenges/challenge_screen.dart';
import 'package:huddle/features/challenges/challenges_screen.dart';

import 'bet_fixtures.dart' show crew;
import 'here_test.dart' show FakeGps;

const _link = 'https://maps.app.goo.gl/abc123';
final _today = dateOnly(DateTime.now());
final _noUrl = find.textContaining(RegExp('https?:|goo\\.gl'), findRichText: true, skipOffstage: false);

Map<String, dynamic> _json([Map<String, dynamic> over = const {}]) => {
      'id': 1, 'owner_id': 1, 'title': 'Gym', 'goal_per_week': 3, 'my_status': 'owner', 'member_ids': [2],
      'location_check': false, 'start_day': dayKey(addDays(_today, -7)), 'end_day': dayKey(addDays(_today, 7)),
      'photos': <Object>[], 'spots': <Object>[], 'checkins': <Object>[], ...over,
    };
const _pin = {'place_lat': 12.9, 'place_lng': 77.5};
Map<String, dynamic> _spot(int user, String name) =>
    {'user_id': user, 'name': name, 'lat': 12.9, 'lng': 77.5, 'active_from': dayKey(_today)};

/// Tall enough that the whole screen is built, so "not found" means not there.
Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(1080, 6000);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(MaterialApp(home: home));
  await tester.pumpAndSettle();
}

Future<void> _screen(WidgetTester tester, Map<String, dynamic> over, [Future<void> Function()? then]) =>
    http.runWithClient(() async {
      await _pump(tester, const ChallengeScreen(1));
      await then?.call();
    }, () => MockClient((r) async => http.Response(jsonEncode(r.url.path == '/bets' ? [] : _json(over)), 200)));

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  String? clipboard;
  setUp(() {
    Session.instance.user = crew.first;
    Session.instance.members = crew;
    clipboard = null;
    GeolocatorPlatform.instance = FakeGps();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (c) async => c.method == 'Clipboard.getData' && clipboard != null ? {'text': clipboard} : null);
  });
  tearDown(() {
    Session.instance.user = null;
    Session.instance.members = [];
  });

  testWidgets('list card: an unpinned link shows as a Maps link', (tester) async {
    await _pump(tester, Scaffold(body: ChallengeCard(Challenge.fromJson(_json({'place': _link})), onTap: () {})));
    expect(find.textContaining('Maps link'), findsOneWidget);
    expect(_noUrl, findsNothing);
  });

  testWidgets('screen and spot dialog: links are never shown', (tester) async {
    await _screen(tester, {
      'place': _link, 'location_check': true, 'spots': [_spot(1, _link), _spot(2, _link)],
    }, () async {
      expect(find.text('Maps link'), findsOneWidget);
      expect(find.text('Pin it'), findsOneWidget, reason: 'the owner is asked to pin the link');
      expect(find.text('Your spot'), findsOneWidget);
      expect(find.text('Their spot'), findsOneWidget);
      expect(find.text("I'm at my spot"), findsOneWidget);
      expect(_noUrl, findsNothing);
      await tester.tap(find.text('Change spot'));
      await tester.pumpAndSettle();
      expect(find.text('Change your spot?'), findsOneWidget);
      expect(_noUrl, findsNothing);
      await tester.enterText(find.byType(TextField), _link);
      await tester.pumpAndSettle();
      expect(find.text('Type a name, not a link'), findsOneWidget);
      expect(tester.widget<TextButton>(find.widgetWithText(TextButton, "I'm there now")).onPressed, isNull);
    });
  });

  testWidgets('check off: the button claims no place; check on: it does', (tester) async {
    await _screen(tester, {'place': 'Cult', ..._pin});
    expect(find.text('I did it today'), findsOneWidget);
    expect(find.text("I'm at Cult"), findsNothing);
    await _screen(tester, {'place': 'Cult', ..._pin, 'location_check': true});
    expect(find.text("I'm at Cult"), findsOneWidget);
    expect(find.text('I did it today'), findsNothing);
  });

  testWidgets('one pinned place: nobody saves a spot, and old ones are ignored', (tester) async {
    await _screen(tester, {'place': 'Cult', ..._pin, 'location_check': true});
    expect(find.text('Works within about 100 m of Cult.'), findsOneWidget);
    expect(find.textContaining('spot'), findsNothing);
    await _screen(tester, {..._pin, 'location_check': true, 'spots': [_spot(1, 'Home'), _spot(2, 'Gold')]});
    expect(find.text("I'm at the pinned place"), findsOneWidget);
    expect(find.text('Pinned place'), findsOneWidget, reason: 'the header still opens the pin');
    expect(find.text('Home'), findsNothing);
    expect(find.text('Gold'), findsNothing);
  });

  testWidgets('an invite says where you can check in', (tester) async {
    await _screen(tester, {'my_status': 'pending', 'place': 'Cult', ..._pin, 'location_check': true});
    expect(find.textContaining('only check in at Cult'), findsOneWidget);
    expect(find.textContaining('own spot'), findsNothing);
  });

  group('editor', () {
    late List<(String, Map<String, dynamic>)> sent;
    late FutureOr<http.Response> Function(String link) resolve;

    Future<void> edit(WidgetTester tester, Map<String, dynamic>? c, Future<void> Function() body) {
      sent = [];
      return http.runWithClient(() async {
        await _pump(tester, Scaffold(body: Builder(
          builder: (x) => TextButton(
              onPressed: () => showChallengeEditor(x, c == null ? null : Challenge.fromJson(c)), child: const Text('open')),
        )));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await body();
      }, () => MockClient((r) async {
            final b = jsonDecode(r.body) as Map<String, dynamic>;
            sent.add((r.url.path, b));
            return r.url.path == '/places/resolve' ? resolve(b['link'] as String) : http.Response('{}', 200);
          }));
    }

    http.Response ok(String? name) => http.Response(jsonEncode({'name': name, 'lat': 12.9, 'lng': 77.5}), 200);
    final place = find.widgetWithText(TextField, 'Place (optional)');
    String placeText(WidgetTester t) => t.widget<TextField>(place).controller!.text;
    Map<String, dynamic> saved() => sent.last.$2;
    Future<void> tap(WidgetTester t, String s) async {
      await t.tap(find.text(s));
      await t.pumpAndSettle();
    }

    setUp(() => resolve = (_) => ok('Cult Fit'));

    testWidgets('a link pasted in the name field becomes the pin and the name, uncut', (tester) async {
      final long = 'https://www.google.com/maps/place/Cult+Fit/@12.1,77.1,17z/data=${'x' * 250}!3d12.9!4d77.5';
      await edit(tester, null, () async {
        await tester.enterText(find.widgetWithText(TextField, 'Name, e.g. Gym'), 'Gym');
        await tester.enterText(place, long);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(sent.single.$2['link'], long);
        expect(placeText(tester), 'Cult Fit');
        expect(find.text('Pinned'), findsOneWidget);
        expect(find.text('Open in Maps'), findsOneWidget);
        expect(find.text('Everyone checks in at Cult Fit, on the day.'), findsOneWidget);
        await tap(tester, 'Start challenge');
      });
      expect(sent.last.$1, '/challenges');
      expect(saved(), containsPair('place', 'Cult Fit'));
      expect(saved(), containsPair('place_lat', 12.9));
      expect(saved(), containsPair('place_lng', 77.5));
    });

    testWidgets('a link that will not open blocks saving and says why', (tester) async {
      resolve = (_) => http.Response('{"error":"That link has no pin in it."}', 400);
      await edit(tester, _json(), () async {
        await tester.enterText(place, _link);
        await tap(tester, 'Save');
        expect(find.text('That link has no pin in it.'), findsOneWidget);
      });
      expect(sent.map((s) => s.$1), everyElement('/places/resolve'));
    });

    testWidgets('a late answer for a link I already replaced is ignored', (tester) async {
      final slow = Completer<http.Response>();
      resolve = (_) => slow.future;
      await edit(tester, _json(), () async {
        await tester.enterText(place, _link);
        await tester.pump(const Duration(seconds: 1));
        await tester.enterText(place, 'Park');
        slow.complete(ok('Cult Fit'));
        await tester.pumpAndSettle();
        expect(placeText(tester), 'Park');
        expect(find.text('Pinned'), findsNothing);
      });
    });

    testWidgets('paste button: takes the link from the clipboard', (tester) async {
      clipboard = 'Cult Fit\n$_link';
      resolve = (_) => ok(null);
      await edit(tester, _json({'place': 'Gym'}), () async {
        await tap(tester, 'Paste a Maps link');
        expect(find.text(_link), findsOneWidget);
        await tap(tester, 'Pin it');
        expect(sent.single.$2['link'], _link);
        expect(placeText(tester), 'Gym', reason: 'the link had no name');
        expect(find.text('Pinned'), findsOneWidget);
      });
    });

    testWidgets('use where I am now, unless the phone is unsure', (tester) async {
      final gps = GeolocatorPlatform.instance as FakeGps;
      await edit(tester, _json(), () async {
        gps.accuracy = 900;
        await tap(tester, 'Use where I am now');
        expect(find.text('Pinned'), findsNothing);
        expect(find.textContaining('too vague'), findsOneWidget);
        gps.accuracy = 18;
        await tap(tester, 'Use where I am now');
        expect(find.text('Pinned'), findsOneWidget);
        expect(find.text('Everyone checks in at the pinned place, on the day.'), findsOneWidget);
        await tap(tester, 'Save');
      });
      expect(saved(), containsPair('place_lat', 12.9));
    });

    testWidgets('the pin is only sent when it changed; Remove sends nulls', (tester) async {
      await edit(tester, _json({'place': 'Cult', ..._pin}), () => tap(tester, 'Save'));
      expect(saved().containsKey('place_lat'), isFalse);
      await edit(tester, _json({'place': 'Cult', ..._pin}), () async {
        await tap(tester, 'Remove');
        expect(find.text('Paste a Maps link'), findsOneWidget);
        expect(find.textContaining('Everyone saves their own spot'), findsOneWidget);
        await tap(tester, 'Save');
      });
      expect(saved(), containsPair('place_lat', null));
      expect(saved(), containsPair('place_lng', null));
    });

    testWidgets('an old link is not shown, and saving something else keeps it', (tester) async {
      await edit(tester, _json({'place': _link}), () async {
        expect(_noUrl, findsNothing);
        expect(placeText(tester), '');
        expect(find.textContaining('This place is only a link'), findsOneWidget);
        await tap(tester, 'Paste a Maps link');
        expect(find.text(_link), findsOneWidget, reason: 'ready to pin');
        await tap(tester, 'Cancel');
        await tap(tester, 'Save');
      });
      expect(saved().containsKey('place'), isFalse);
    });
  });
}
