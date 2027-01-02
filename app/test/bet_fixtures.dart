import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/features/bets/bet_model.dart';

// Side A is Madhav (1) and Riya (3) where there are two, side B is Hemang (2), and Asha (4) is the spare person or judge.
const crew = [
  User(id: 1, username: 'madhav', displayName: 'Madhav', color: '#E8553D'),
  User(id: 2, username: 'hemang', displayName: 'Hemang', color: '#2F6FDE'),
  User(id: 3, username: 'riya', displayName: 'Riya', color: '#3E8E5E'),
  User(id: 4, username: 'asha', displayName: 'Asha', color: '#8E5BD8'),
];

String nameOf(int id) => crew.firstWhere((u) => u.id == id).displayName;

Map<String, dynamic> proofJson(int userId, String status, {int id = 9, String kind = 'image', String? note}) => {
      'id': id, 'user_id': userId, 'url': 'https://x/upload/p.jpg', 'thumb_url': null, 'kind': kind,
      'caption': null, 'status': status, 'note': note, 'created_at': '2027-01-05T10:00:00.000Z',
    };

/// A bet exactly as the API contract sends it; [over] replaces fields.
Map<String, dynamic> betJson([Map<String, dynamic> over = const {}]) => {
      'id': 7, 'creator_id': 1, 'challenge_id': null, 'challenge_title': null, 'title': 'India wins Sunday',
      'emoji': '🏏', 'dare': '50 push-ups', 'deadline': '2027-01-04T12:30:00.000Z', 'decider': 'agree',
      'judge_id': null, 'secret': false, 'status': 'live', 'side_a': [1], 'side_b': [2], 'pending_ids': <int>[],
      'answers': {'a': null, 'b': null}, 'judge_answer': null, 'judge_since': null, 'winner': null,
      'score_a': null, 'score_b': null, 'proofs': <Map<String, dynamic>>[], 'let_off_ids': <int>[],
      'decided_at': null, 'done_at': null, 'created_at': '2027-01-01T09:00:00.000Z',
      ...over,
    };

Bet bet([Map<String, dynamic> over = const {}]) => Bet.fromJson(betJson(over));

/// Runs [body] against a fake server; [reply] returns the JSON for a request.
Future<void> withApi(Object? Function(http.Request) reply, Future<void> Function() body) => http.runWithClient(
      body,
      () => MockClient((r) async => http.Response.bytes(utf8.encode(jsonEncode(reply(r))), 200)),
    );

/// A phone-sized screen, settled past the fake server's reply.
Future<void> pumpPhone(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: w));
  await tester.pumpAndSettle();
}
