import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/features/friends/common.dart';
import 'package:huddle/features/requests/feature_requests_screen.dart';
import 'package:huddle/features/update/whats_new_screen.dart';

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
    expect(requestStatuses.map((s) => s.$1), ['new', 'approved', 'building', 'ready', 'planned', 'doing', 'done', 'declined']);
    for (final (_, _, c) in requestStatuses) {
      expect(onColor(c), isNotNull);
    }
  });

  test('build progress lines and voice fields', () {
    FeatureRequest r(String status, {String? mode, String? rel}) => FeatureRequest.fromJson({
          'id': 7, 'user_id': 2, 'title': 'Polls', 'status': status, 'build_mode': mode, 'released_in': rel,
          'voice_url': 'https://res.cloudinary.com/x/video/upload/a.m4a', 'transcript': 'polls please',
          'created_at': '2026-12-25T10:00:00.000Z',
        });
    expect(r('new').voiceUrl, contains('a.m4a'));
    expect(r('new').transcript, 'polls please');
    expect(progressLine(r('new')), isNull);
    expect(progressLine(r('approved', mode: 'local')), contains('/build-feature 7'));
    expect(progressLine(r('approved', mode: 'wait')), contains('Claude'));
    expect(progressLine(r('ready')), contains('next update'));
    expect(progressLine(r('done', rel: '0.1.30')), contains('0.1.30'));
    expect(progressLine(r('done')), isNull);
  });

  test('image url is optional on a request', () {
    Map<String, dynamic> j(String? img) =>
        {'id': 1, 'user_id': 2, 'title': 'Bug', 'image_url': img, 'created_at': '2026-12-25T10:00:00.000Z'};
    expect(FeatureRequest.fromJson(j(null)).imageUrl, isNull);
    expect(FeatureRequest.fromJson(j('https://res.cloudinary.com/x/image/upload/a.jpg')).imageUrl, contains('a.jpg'));
  });

  test('changelog parses GitHub releases', () {
    final notes = parseReleases([
      {'name': 'ETP 0.1.30', 'published_at': '2026-12-26T10:00:00Z', 'body': '- Fixes\n\n**New, thanks to the crew:**\n- Polls, requested by Ravi'},
      {'name': 'ETP 0.1.29', 'published_at': '2026-12-20T10:00:00Z', 'body': null, 'draft': true},
      {'name': 'ETP 0.1.31 (test)', 'published_at': '2026-12-27T10:00:00Z', 'body': 'x', 'prerelease': true},
    ]);
    expect(notes.length, 1);
    expect(notes.first.version, '0.1.30');
    expect(notes.first.notes, contains('Polls, requested by Ravi'));
    expect(notes.first.notes, isNot(contains('**')));
  });
}
