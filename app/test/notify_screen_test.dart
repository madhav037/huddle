import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/core/session.dart';
import 'package:huddle/features/notify/notify_screen.dart';
import 'package:huddle/features/notify/popup_service.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  const me = User(id: 1, username: 'me', displayName: 'Madhu', color: '#E8553D', isAdmin: true);
  setUp(() {
    Session.instance.user = me;
    Session.instance.members = [
      me,
      for (var i = 2; i <= 9; i++) User(id: i, username: 'u$i', displayName: 'Friend $i', color: '#2F6FDE'),
    ];
  });

  Future<void> pump(WidgetTester tester, Widget w) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: w));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('send tab, picking people, and the rule sheet render', (tester) async {
    await pump(tester, const NotifyScreen());
    expect(find.text('Everyone'), findsOneWidget);
    await tester.tap(find.text('Friend 2'));
    await tester.pump();
    final everyone = tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Everyone'));
    expect(everyone.selected, isFalse, reason: 'picking a person switches off Everyone');

    await tester.ensureVisible(find.text('Send now'));
    await tester.tap(find.text('Send now'));
    await tester.pump();
    expect(find.text('Add a title and a message.'), findsOneWidget);

    await tester.tap(find.text('Rules'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New rule'));
    await tester.pumpAndSettle();
    expect(find.text('Has nothing planned'), findsOneWidget);
    await tester.tap(find.text('Hasn’t posted'));
    await tester.pump();
    expect(find.text('A post is a photo, video, comment or new event.'), findsOneWidget);
  });

  testWidgets('pop-up card shows the message and closes', (tester) async {
    await pump(
      tester,
      Builder(
        builder: (c) => TextButton(
          onPressed: () => showDialog<void>(
            context: c,
            builder: (_) => const PopupCard(title: 'Hey Madhu', body: 'Goa?'),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Hey Madhu'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Hey Madhu'), findsNothing);
  });
}
