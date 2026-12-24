import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Pings the server at launch. If it's slow to answer (Render's free server
/// naps after 15 idle minutes), covers the app with a bouncing-mascot screen
/// until it wakes, then fades into the app.
class WakeGate extends StatefulWidget {
  final Widget child;
  const WakeGate({super.key, required this.child});

  @override
  State<WakeGate> createState() => _WakeGateState();
}

class _WakeGateState extends State<WakeGate> {
  bool _waking = false;
  bool _done = false;
  bool _gone = false; // fade-out finished
  Timer? _showTimer;

  @override
  void initState() {
    super.initState();
    // Only show the screen if the ping takes noticeably long.
    _showTimer = Timer(const Duration(milliseconds: 700), () {
      if (!_done && mounted) setState(() => _waking = true);
    });
    Api.instance.get('/health').then((_) {}, onError: (_) {}).whenComplete(() {
      _done = true;
      _showTimer?.cancel();
      if (!mounted) return;
      // Never shown: drop it now. Shown: let the fade run, onEnd removes it.
      setState(() => _waking ? _waking = false : _gone = true);
    });
  }

  @override
  void dispose() {
    _showTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      IgnorePointer(
        ignoring: !_waking,
        child: AnimatedOpacity(
          opacity: _waking ? 1 : 0,
          duration: const Duration(milliseconds: 450),
          onEnd: () {
            if (_done && !_waking && mounted) setState(() => _gone = true);
          },
          child: _gone ? const SizedBox.shrink() : const WakeScreen(),
        ),
      ),
    ]);
  }
}

class WakeScreen extends StatefulWidget {
  const WakeScreen({super.key});

  @override
  State<WakeScreen> createState() => _WakeScreenState();
}

class _WakeScreenState extends State<WakeScreen> with SingleTickerProviderStateMixin {
  static const _lines = [
    'Waking the server…',
    'It was napping. Classic timepass.',
    'Splashing water on its face…',
    'Finding its calendar…',
    'Almost there, promise.',
  ];
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  late final Timer _lineTimer;
  int _line = 0;

  @override
  void initState() {
    super.initState();
    _lineTimer = Timer.periodic(const Duration(milliseconds: 3200), (_) {
      if (mounted) setState(() => _line = (_line + 1) % _lines.length);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    _lineTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Palette.tomato,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedBuilder(
            animation: _c,
            builder: (context, child) {
              final t = _c.value;
              final hop = math.sin(t * math.pi).abs(); // 0 → 1 → 0 each beat
              final squash = 1 - 0.12 * (1 - hop) * (1 - hop);
              return Column(children: [
                Transform.translate(
                  offset: Offset(0, -60 * hop),
                  child: Transform.rotate(
                    angle: 0.12 * math.sin(t * 2 * math.pi),
                    child: Transform.scale(scaleX: 2 - squash, scaleY: squash, child: child),
                  ),
                ),
                // shadow shrinks as it hops
                Container(
                  width: 110 - 50 * hop,
                  height: 14,
                  decoration: BoxDecoration(
                    color: Palette.ink.withValues(alpha: 0.25 - 0.12 * hop),
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ]);
            },
            child: Image.asset('assets/logo.png', width: 190, height: 190),
          ),
          const SizedBox(height: 36),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: Text(_lines[_line],
                key: ValueKey(_line),
                textAlign: TextAlign.center,
                style: HuddleTheme.display(24, color: Palette.paper)),
          ),
          const SizedBox(height: 10),
          Text('Free server, so it naps when nobody’s around. Up to a minute.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Palette.paper.withValues(alpha: 0.8))),
        ]),
      ),
    );
  }
}
