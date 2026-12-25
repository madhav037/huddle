import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/features/friends/common.dart';
import 'package:huddle/features/requests/feature_requests_screen.dart';

void main() {
  test('parses a feature request', () {
    final r = FeatureRequest.fromJson({
      'id': 3, 'user_id': 2, 'title': 'Dark mode', 'details': null, 'status': 'planned',
      'admin_note': 'Next week', 'created_at': '2026-12-25T10:00:00.000Z', 'updated_at': '2026-12-25T11:00:00.000Z',
    });
    expect(r.status, 'planned');
    expect(r.adminNote, 'Next week');
    expect(r.details, isNull);
  });

  test('admin patch trims the note and clears a blank one', () {
    expect(requestPatch('doing', '  on it '), {'status': 'doing', 'admin_note': 'on it'});
    expect(requestPatch('done', '   '), {'status': 'done', 'admin_note': null});
  });

  test('every status matches the contract and has readable pill text', () {
    expect(requestStatuses.map((s) => s.$1), ['new', 'planned', 'doing', 'done', 'declined']);
    for (final (_, _, c) in requestStatuses) {
      expect(onColor(c), isNotNull);
    }
  });
}
