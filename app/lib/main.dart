import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'core/wake_gate.dart';
import 'features/auth/login_screen.dart';
import 'features/push/push_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeSetting.instance.load();
  await Session.instance.restore();
  runApp(const HuddleApp());
  PushService.init(); // fire and forget; no-op where unsupported
}

class HuddleApp extends StatefulWidget {
  const HuddleApp({super.key});

  @override
  State<HuddleApp> createState() => _HuddleAppState();
}

class _HuddleAppState extends State<HuddleApp> with WidgetsBindingObserver {
  bool _dark = false;

  bool _wantDark() => ThemeSetting.isDarkFor(
      ThemeSetting.instance.mode, WidgetsBinding.instance.platformDispatcher.platformBrightness);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ThemeSetting.instance.addListener(_sync);
    _dark = Palette.dark = _wantDark();
  }

  @override
  void dispose() {
    ThemeSetting.instance.removeListener(_sync);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _sync();

  void _sync() {
    final d = _wantDark();
    if (d == _dark) return;
    // Palette colours are read while building, so every widget (including const
    // ones) must rebuild once, like a hot reload does.
    setState(() => _dark = Palette.dark = d);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      void mark(Element e) {
        e.markNeedsBuild();
        e.visitChildren(mark);
      }
      if (mounted) (context as Element).visitChildren(mark);
    });
  }

  @override
  Widget build(BuildContext context) {
    Palette.dark = _dark;
    return ListenableBuilder(
      listenable: Session.instance,
      builder: (context, _) => MaterialApp(
        title: 'ETP',
        debugShowCheckedModeBanner: false,
        builder: (context, child) => WakeGate(child: child!),
        theme: _dark ? HuddleTheme.dark() : HuddleTheme.light(),
        home: Session.instance.user == null ? const LoginScreen() : const AppShell(),
      ),
    );
  }
}
