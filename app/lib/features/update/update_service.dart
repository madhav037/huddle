import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';

const _latestUrl = 'https://api.github.com/repos/madhav037/huddle/releases/latest';
const altStoreSourceUrl = 'https://github.com/madhav037/huddle/releases/latest/download/altstore-source.json';

/// A GitHub release newer than this install. CI tags releases `v0.1.<run>`
/// and builds with `--build-number=<run>`, so the tag's last number is the build.
class ReleaseInfo {
  final int build;
  final String version;
  final String notes;
  final String? apkUrl;
  const ReleaseInfo({required this.build, required this.version, required this.notes, this.apkUrl});

  static ReleaseInfo? fromJson(Map<String, dynamic> j) {
    final tag = j['tag_name'] as String? ?? '';
    final build = int.tryParse(tag.split('.').last);
    if (build == null) return null;
    String? apk;
    for (final a in (j['assets'] as List? ?? const [])) {
      if (a is Map && a['name'] == 'huddle.apk') apk = a['browser_download_url'] as String?;
    }
    return ReleaseInfo(
      build: build,
      version: tag.startsWith('v') ? tag.substring(1) : tag,
      notes: (j['body'] as String? ?? '').replaceAll('**', '').trim(),
      apkUrl: apk,
    );
  }
}

class UpdateService {
  static AppLifecycleListener? _listener;
  static BuildContext? _context;
  static DateTime _lastCheck = DateTime.fromMillisecondsSinceEpoch(0);
  static int? _dismissedBuild; // "Later" hides that build until the app is restarted
  static bool _showing = false;

  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// The newer release, or null when up to date. Throws when GitHub can't be reached.
  static Future<ReleaseInfo?> newerRelease() async {
    final res = await http.get(Uri.parse(_latestUrl), headers: {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'ETP-app',
    }).timeout(const Duration(seconds: 15));
    if (res.statusCode == 404) return null; // no release yet
    if (res.statusCode != 200) throw Exception('GitHub said ${res.statusCode}');
    final latest = ReleaseInfo.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    final mine = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    return latest != null && latest.build > mine ? latest : null;
  }

  /// At app start and whenever the app comes back to the foreground, so a new
  /// release shows up without a cold restart. Quiet and non-blocking.
  static void checkOnStart(BuildContext context) {
    if (!supported) return;
    _context = context; // latest shell, e.g. after logging out and back in
    _listener ??= AppLifecycleListener(onResume: _checkLatest);
    Future.delayed(const Duration(seconds: 3), _checkLatest);
  }

  static void _checkLatest() {
    final c = _context;
    if (c != null && c.mounted) _quietCheck(c);
  }

  static Future<void> _quietCheck(BuildContext context) async {
    // GitHub allows 60 unauthenticated calls an hour per IP; 5 min apart is plenty.
    if (_showing || DateTime.now().difference(_lastCheck) < const Duration(minutes: 5)) return;
    _lastCheck = DateTime.now();
    try {
      final r = await newerRelease();
      if (r == null || r.build == _dismissedBuild || !context.mounted) return;
      await _show(context, r);
    } catch (e) {
      debugPrint('Update check skipped: $e'); // offline or rate-limited: try on next resume
    }
  }

  /// From the Profile row: always answers, even "you're up to date".
  static Future<void> checkNow(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await newerRelease();
      if (!context.mounted) return;
      if (r == null) {
        messenger.showSnackBar(const SnackBar(content: Text("You're on the newest version.")));
      } else {
        await _show(context, r);
      }
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't check for updates. Try again in a bit.")));
    }
  }

  static Future<void> _show(BuildContext context, ReleaseInfo r) async {
    _showing = true;
    try {
      final updating = await showDialog<bool>(context: context, builder: (_) => _UpdateDialog(release: r));
      if (updating != true) _dismissedBuild = r.build;
    } finally {
      _showing = false;
    }
  }
}

class _UpdateDialog extends StatefulWidget {
  final ReleaseInfo release;
  const _UpdateDialog({required this.release});
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  StreamSubscription<OtaEvent>? _sub;
  double? _progress; // 0..1 while downloading
  bool _downloading = false;
  bool _installing = false;
  String? _error;

  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _download() {
    final url = widget.release.apkUrl;
    if (url == null) {
      setState(() => _error = "This release has no Android file yet. Try again later.");
      return;
    }
    setState(() {
      _downloading = true;
      _installing = false;
      _error = null;
      _progress = null;
    });
    _sub?.cancel();
    _sub = OtaUpdate().execute(url, destinationFilename: 'etp-update.apk').listen((e) {
      if (!mounted) return;
      setState(() {
        switch (e.status) {
          case OtaStatus.DOWNLOADING:
            final p = double.tryParse(e.value ?? '');
            _progress = p == null ? null : p / 100;
          case OtaStatus.INSTALLING:
          case OtaStatus.INSTALLATION_DONE:
            _downloading = false;
            _installing = true;
          default:
            _downloading = false;
            _error = "The download didn't finish. Check your connection and try again.";
        }
      });
    }, onError: (_) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = "The download didn't finish. Check your connection and try again.";
        });
      }
    });
  }

  Future<void> _openStore() async {
    final source = Uri.encodeComponent(altStoreSourceUrl);
    // SideStore first (the iPhone guide uses it), then AltStore; both take the same source link.
    for (final scheme in ['sidestore', 'altstore']) {
      try {
        if (await launchUrl(Uri.parse('$scheme://source?url=$source'), mode: LaunchMode.externalApplication)) return;
      } catch (_) {}
    }
    if (!mounted) return;
    await Clipboard.setData(const ClipboardData(text: altStoreSourceUrl));
    if (mounted) {
      setState(() => _error = "Couldn't open SideStore, so the source link is copied. In SideStore, go to Sources, tap +, and paste it.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.release;
    final text = Theme.of(context).textTheme;
    return Dialog(
      backgroundColor: Palette.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: Palette.ink, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('ETP ${r.version} is here', style: HuddleTheme.display(26)),
          const SizedBox(height: 10),
          if (r.notes.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: SingleChildScrollView(child: Text(r.notes, style: text.bodyMedium)),
            )
          else
            Text('Fixes and small improvements.', style: text.bodyMedium),
          const SizedBox(height: 14),
          if (_ios)
            Text('Open SideStore (or AltStore), go to My Apps and tap Update next to ETP.',
                style: text.bodyMedium?.copyWith(color: Palette.inkSoft)),
          if (_downloading) ...[
            LinearProgressIndicator(
              value: _progress,
              color: Palette.ink,
              backgroundColor: Palette.line,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 6),
            Text(_progress == null ? 'Downloading…' : 'Downloading… ${(_progress! * 100).round()}%',
                style: text.bodySmall?.copyWith(color: Palette.inkSoft)),
          ],
          if (_installing)
            Text(
                'Android is opening the installer. Tap Install. If it says installs from unknown apps '
                'aren\'t allowed, tap Settings, turn on "Allow from this source", then come back and tap Update again.',
                style: text.bodyMedium?.copyWith(color: Palette.inkSoft)),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: text.bodyMedium?.copyWith(color: Palette.danger)),
          ],
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Palette.ink, minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.pop(context, _installing),
              child: Text(_installing ? 'Close' : 'Later'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _downloading ? null : (_ios ? _openStore : _download),
              child: Text(_ios ? 'Update in SideStore' : (_installing || _error != null ? 'Update again' : 'Update')),
            ),
          ]),
        ]),
      ),
    );
  }
}
