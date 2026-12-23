import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../profile/profile_screen.dart';

/// White or ink, whichever has the higher contrast ratio on [bg].
Color onColor(Color bg) {
  final l = bg.computeLuminance();
  final vsWhite = 1.05 / (l + 0.05);
  final vsInk = (l + 0.05) / (Palette.ink.computeLuminance() + 0.05);
  return vsWhite >= vsInk ? Colors.white : Palette.ink;
}

const inkSide = BorderSide(color: Palette.ink, width: 1.5);

/// Initial on the person's colour, ringed in ink.
class Avatar extends StatelessWidget {
  final User? user;
  final double size;
  const Avatar(this.user, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final c = user?.colorValue ?? Palette.busy;
    final name = user?.displayName ?? '?';
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.fromBorderSide(inkSide)),
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: HuddleTheme.display(size * 0.45, color: onColor(c)),
      ),
    );
  }
}

/// App-bar action that opens the profile screen.
class MeAvatarButton extends StatelessWidget {
  const MeAvatarButton({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Session.instance,
        builder: (context, _) => IconButton(
          tooltip: 'Your profile',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen())),
          icon: Avatar(Session.instance.user, size: 34),
        ),
      );
}

/// Spinner that turns into a calm "waking the server" note if it takes a while
/// (the free server sleeps and needs ~50 s to start).
class Waiting extends StatefulWidget {
  const Waiting({super.key});
  @override
  State<Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<Waiting> {
  bool _slow = false;
  late final Timer _t;

  @override
  void initState() {
    super.initState();
    _t = Timer(const Duration(seconds: 6), () => setState(() => _slow = true));
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: Palette.ink)),
            if (_slow) ...[
              const SizedBox(height: 20),
              Text('Waking the server…', style: HuddleTheme.display(20)),
              const SizedBox(height: 6),
              const Text('It naps when nobody is around. Give it up to a minute.',
                  textAlign: TextAlign.center, style: TextStyle(color: Palette.inkSoft)),
            ],
          ]),
        ),
      );
}

class ErrorRetry extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const ErrorRetry(this.error, this.onRetry, {super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text("That didn't load", style: HuddleTheme.display(22)),
            const SizedBox(height: 8),
            Text('$error', textAlign: TextAlign.center, style: const TextStyle(color: Palette.inkSoft)),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ]),
        ),
      );
}

/// FutureBuilder with the house loading and error states.
class AsyncView<T> extends StatelessWidget {
  final Future<T> future;
  final VoidCallback onRetry;
  final Widget Function(BuildContext, T) builder;
  const AsyncView({super.key, required this.future, required this.onRetry, required this.builder});

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Waiting();
          if (snap.hasError) return ErrorRetry(snap.error!, onRetry);
          return builder(context, snap.data as T);
        },
      );
}

class EmptyNote extends StatelessWidget {
  final String title;
  final String body;
  const EmptyNote(this.title, this.body, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: HuddleTheme.display(20)),
          const SizedBox(height: 6),
          Text(body, style: const TextStyle(color: Palette.inkSoft, fontSize: 15)),
        ]),
      );
}

/// Inline error for forms inside sheets, where a SnackBar would sit behind the scrim.
class FormError extends StatelessWidget {
  final String? message;
  const FormError(this.message, {super.key});
  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(message!, style: const TextStyle(color: Palette.danger, fontWeight: FontWeight.w600)),
        );
}

void toast(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));

/// Colour picker grid used by admin and profile.
class ColorGrid extends StatelessWidget {
  final Color? selected;
  final ValueChanged<Color> onPick;
  const ColorGrid({super.key, required this.selected, required this.onPick});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final c in Palette.friendColors)
            Semantics(
              label: 'Colour ${toHex(c)}',
              selected: selected != null && toHex(selected!) == toHex(c),
              button: true,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => onPick(c),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: Palette.ink,
                        width: selected != null && toHex(selected!) == toHex(c) ? 4 : 1.5),
                  ),
                  child: selected != null && toHex(selected!) == toHex(c)
                      ? Icon(Icons.check_rounded, color: onColor(c))
                      : null,
                ),
              ),
            ),
        ],
      );
}
