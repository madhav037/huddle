import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../friends/common.dart';

const _releasesUrl = 'https://api.github.com/repos/madhav037/huddle/releases?per_page=30';

typedef ReleaseNote = ({String version, DateTime date, String notes});

/// GitHub release JSON → notes, with markdown bold markers dropped for plain display.
List<ReleaseNote> parseReleases(List<dynamic> json) => [
      for (final r in json.cast<Map<String, dynamic>>())
        if (r['draft'] != true && r['prerelease'] != true) // test builds are only for the admin
          (
            version: ((r['name'] ?? r['tag_name'] ?? '') as String).replaceFirst('ETP ', ''),
            date: DateTime.parse(r['published_at'] as String).toLocal(),
            notes: ((r['body'] ?? '') as String).replaceAll('**', '').trim(),
          ),
    ];

Future<List<ReleaseNote>> _load() async {
  final res = await http.get(Uri.parse(_releasesUrl)).timeout(const Duration(seconds: 20));
  if (res.statusCode != 200) throw Exception('GitHub said ${res.statusCode}');
  return parseReleases(jsonDecode(res.body) as List);
}

/// Changelog: every release with its notes, including who asked for each new feature.
class WhatsNewScreen extends StatefulWidget {
  const WhatsNewScreen({super.key});
  @override
  State<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends State<WhatsNewScreen> {
  late Future<List<ReleaseNote>> _items = _load();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text("What's new")),
        body: AsyncView(
          future: _items,
          onRetry: () => setState(() => _items = _load()),
          builder: (context, List<ReleaseNote> items) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (items.isEmpty) const EmptyNote('No releases yet', 'Updates will show up here.'),
              for (final r in items)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Palette.paper,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.fromBorderSide(inkSide),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
                      Text(r.version, style: HuddleTheme.display(20, weight: FontWeight.w700)),
                      Text(DateFormat('d MMM yyyy').format(r.date), style: TextStyle(color: Palette.inkSoft)),
                    ]),
                    if (r.notes.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(r.notes, style: const TextStyle(fontSize: 15, height: 1.4)),
                    ],
                  ]),
                ),
            ],
          ),
        ),
      );
}
