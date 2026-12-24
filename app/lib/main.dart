import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'core/wake_gate.dart';
import 'features/auth/login_screen.dart';
import 'features/push/push_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Session.instance.restore();
  runApp(const HuddleApp());
  PushService.init(); // fire and forget; no-op where unsupported
}

class HuddleApp extends StatelessWidget {
  const HuddleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Session.instance,
      builder: (context, _) => MaterialApp(
        title: 'ETP',
        debugShowCheckedModeBanner: false,
        builder: (context, child) => WakeGate(child: child!),
        theme: HuddleTheme.light(),
        home: Session.instance.user == null ? const LoginScreen() : const AppShell(),
      ),
    );
  }
}
