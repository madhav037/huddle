import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/theme.dart';
import 'package:huddle/features/friends/admin_screen.dart';
import 'package:huddle/features/friends/common.dart';
import 'package:huddle/features/friends/crew_screen.dart';
import 'package:huddle/features/media/media_thumb.dart';
import 'package:huddle/features/media/upload.dart';
import 'package:huddle/features/memories/memories_screen.dart';

void main() {
  group('status expiry', () {
    test('tonight ends at 23:59:59 today', () {
      expect(statusExpiry('tonight', DateTime(2026, 12, 24, 15)), DateTime(2026, 12, 24, 23, 59, 59));
    });
    test('weekend ends Sunday night, including on Sunday', () {
      expect(statusExpiry('weekend', DateTime(2026, 12, 24)), DateTime(2026, 12, 27, 23, 59, 59)); // Thu
      expect(statusExpiry('weekend', DateTime(2026, 12, 27, 10)), DateTime(2026, 12, 27, 23, 59, 59)); // Sun
      expect(statusExpiry('weekend', DateTime(2026, 12, 28)), DateTime(2027, 1, 3, 23, 59, 59)); // Mon, year wrap
    });
  });

  group('birthdays', () {
    test('counts days, wrapping the year', () {
      expect(daysUntilBirthday('1999-12-24', DateTime(2026, 12, 24, 20)), 0);
      expect(daysUntilBirthday('1999-12-26', DateTime(2026, 12, 24)), 2);
      expect(daysUntilBirthday('1999-01-02', DateTime(2026, 12, 30)), 3);
      expect(daysUntilBirthday(null, DateTime(2026)), isNull);
    });
    test('Feb 29 lands on Mar 1 in non-leap years', () {
      expect(daysUntilBirthday('2000-02-29', DateTime(2027, 2, 27)), 2);
      expect(daysUntilBirthday('2000-02-29', DateTime(2028, 2, 27)), 2);
    });
    test('note only within two weeks', () {
      expect(birthdayNote('1999-12-25', DateTime(2026, 12, 24)), 'Birthday tomorrow');
      expect(birthdayNote('1999-06-01', DateTime(2026, 12, 24)), isNull);
    });
  });

  group('media payload', () {
    test('video thumb is a JPG of the transformed URL', () {
      expect(
        thumbFor('https://res.cloudinary.com/x/video/upload/v1/huddle/abc.mp4', 'video'),
        'https://res.cloudinary.com/x/video/upload/c_fill,w_480,h_480,q_auto/v1/huddle/abc.jpg',
      );
    });
    test('builds POST /media body from the Cloudinary response', () {
      final body = mediaPayload(
        day: '2026-12-24',
        eventId: 7,
        kind: 'video',
        caption: '  sunset ',
        cloud: {
          'secure_url': 'https://res.cloudinary.com/x/video/upload/v1/a.mov',
          'public_id': 'huddle/a',
          'width': 1080,
          'height': 1920.0,
          'duration': 12.5,
        },
      );
      expect(body, {
        'day': '2026-12-24',
        'event_id': 7,
        'kind': 'video',
        'url': 'https://res.cloudinary.com/x/video/upload/v1/a.mov',
        'thumb_url': 'https://res.cloudinary.com/x/video/upload/c_fill,w_480,h_480,q_auto/v1/a.jpg',
        'public_id': 'huddle/a',
        'caption': 'sunset',
        'width': 1080,
        'height': 1920,
        'duration': 12.5,
      });
    });
    test('photo without event or caption omits them', () {
      final body = mediaPayload(
        day: '2026-12-24',
        kind: 'photo',
        caption: '',
        cloud: {'secure_url': 'https://res.cloudinary.com/x/image/upload/v1/p.jpg', 'public_id': 'p'},
      );
      expect(body.containsKey('event_id'), isFalse);
      expect(body.containsKey('caption'), isFalse);
      expect(body['thumb_url'], 'https://res.cloudinary.com/x/image/upload/c_fill,w_480,h_480,q_auto/v1/p.jpg');
    });
    test('duration format', () => expect(formatDuration(65.4), '1:05'));
  });

  group('memories', () {
    test('mosaic rows use every shown tile, capped at 7', () {
      expect(mosaicRows(0), isEmpty);
      expect(mosaicRows(1), [1]);
      expect(mosaicRows(2), [2]);
      expect(mosaicRows(3), [1, 2]);
      expect(mosaicRows(4), [2, 2]);
      expect(mosaicRows(5), [1, 2, 2]);
      expect(mosaicRows(6), [3, 3]);
      expect(mosaicRows(20), [1, 3, 3]);
    });
    test('ago labels', () {
      final now = DateTime(2026, 12, 24);
      expect(agoLabel('2025-12-24', now), '1 year ago');
      expect(agoLabel('2024-12-25', now), '1 year ago');
      expect(agoLabel('2026-11-24', now), '1 month ago');
      expect(agoLabel('2026-12-23', now), 'Yesterday');
      expect(agoLabel('2026-12-14', now), 'Last week');
    });
  });

  group('admin', () {
    test('usernames follow the contract', () {
      expect(validUsername('maya_k.2'), isTrue);
      expect(validUsername('Al'), isFalse);
      expect(validUsername('has space'), isFalse);
      expect(validUsername('a' * 21), isFalse);
    });
    test('generated passwords are long enough and unambiguous', () {
      final p = generatePassword(Random(1));
      expect(p.length, 10);
      expect(p, isNot(matches(RegExp('[0O1lI]'))));
    });
  });

  test('text on colour slabs picks the higher-contrast ink', () {
    expect(onColor(const Color(0xFFD4B21E)), Palette.ink); // yellow
    expect(onColor(const Color(0xFF2F6FDE)), Colors.white); // blue
  });
}
