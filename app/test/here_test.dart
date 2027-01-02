import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:huddle/core/api.dart';
import 'package:huddle/features/challenges/here.dart';

class FakeGps extends GeolocatorPlatform {
  bool on = true, mocked = false, fails = false;
  double accuracy = 18;
  LocationPermission permission = LocationPermission.whileInUse;

  @override
  Future<bool> isLocationServiceEnabled() async => on;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async => permission;
  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    if (fails) throw Exception('no fix');
    return Position(
      latitude: 12.9, longitude: 77.5, accuracy: accuracy, timestamp: DateTime(2027), altitude: 0, altitudeAccuracy: 0,
      heading: 0, headingAccuracy: 0, speed: 0, speedAccuracy: 0, isMocked: mocked,
    );
  }
}

void main() {
  late FakeGps gps;
  setUp(() => GeolocatorPlatform.instance = gps = FakeGps());

  test('sends the position, and says when a mock app made it up', () async {
    expect(await whereAmI(), {'lat': 12.9, 'lng': 77.5, 'accuracy': 18.0, 'mocked': false});
    gps.mocked = true;
    expect((await whereAmI())['mocked'], true);
  });

  test('explains what to fix when there is no position', () async {
    Matcher says(String s) => throwsA(isA<ApiException>().having((e) => e.message, 'message', contains(s)));
    gps.fails = true;
    await expectLater(whereAmI(), says('near a window'));
    gps.permission = LocationPermission.denied;
    await expectLater(whereAmI(), says('needs your location'));
    gps.permission = LocationPermission.deniedForever;
    await expectLater(whereAmI(), says('settings'));
    gps.on = false;
    await expectLater(whereAmI(), says('Turn on'));
  });

  testWidgets('naming a spot: needs a name, warns when changing', (tester) async {
    String? got;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => got = await showDialog<String>(context: context, builder: (_) => const SpotDialog(changing: true)),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('counts from tomorrow'), findsOneWidget);
    expect(find.textContaining('can see your spot'), findsOneWidget);
    await tester.tap(find.text("I'm there now"));
    await tester.pumpAndSettle();
    expect(find.byType(SpotDialog), findsOneWidget, reason: 'no name yet');
    await tester.enterText(find.byType(TextField), ' Cult Fit ');
    await tester.pump();
    await tester.tap(find.text("I'm there now"));
    await tester.pumpAndSettle();
    expect(got, 'Cult Fit');
  });
}
