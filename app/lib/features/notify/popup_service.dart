import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';

/// Shows the admin's pop-up messages: at start, whenever the app comes back to
/// the foreground, and when a pop-up push arrives while it's open. The server
/// keeps them until seen, so iPhones (no push) get them too.
class PopupService {
  static AppLifecycleListener? _listener;
  static BuildContext? _context;
  static bool _showing = false;

  static void start(BuildContext context) {
    _context = context; // latest shell, e.g. after logging out and back in
    _listener ??= AppLifecycleListener(onResume: check);
    check();
  }

  static Future<void> check() async {
    final c = _context;
    if (_showing || c == null || !c.mounted || Session.instance.user == null) return;
    _showing = true;
    try {
      final list = (await Api.instance.get('/messages/popups') as List).cast<Map<String, dynamic>>();
      for (final m in list) {
        if (!c.mounted) return;
        await showDialog<void>(
          context: c,
          builder: (_) => PopupCard(title: m['title'] as String, body: m['body'] as String),
        );
        await Api.instance.post('/messages/${m['id']}/seen');
      }
    } catch (e) {
      debugPrint('Pop-up check skipped: $e'); // offline: try on next resume
    } finally {
      _showing = false;
    }
  }
}

class PopupCard extends StatelessWidget {
  final String title, body;
  const PopupCard({super.key, required this.title, required this.body});

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Palette.paper,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: const BorderSide(color: Palette.ink, width: 1.5),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Image.asset('assets/logo.png', height: 72),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: HuddleTheme.display(26)),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: SingleChildScrollView(
              child: Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, height: 1.35)),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: const StadiumBorder()),
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
    ),
  );
}
