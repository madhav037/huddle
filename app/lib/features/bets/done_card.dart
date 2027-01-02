import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../friends/common.dart' show inkSide;
import '../media/upload.dart';
import 'bet_model.dart';

// The card is shared as a picture, so it looks the same in light and dark mode.
const _paper = Color(0xFFF6F1E7), _ink = Color(0xFF161412), _inkSoft = Color(0xFF5B554D), _amber = Color(0xFFF2A541);

/// The picture for a finished bet: the first accepted proof, or null when everyone was let off.
String? doneImage(Bet b, {bool compact = false}) {
  final p = b.proofs.where((p) => p.accepted).firstOrNull;
  if (p == null) return null;
  if (p.isVideo || compact) return p.thumbUrl ?? thumbFor(p.url, p.isVideo ? 'video' : 'photo');
  return cloudinaryTransform(p.url, 'c_fill,w_1080,h_1080,q_auto');
}

/// A finished bet: the proof, the stamp, who beat whom, and the dare. [compact] is the Memories row.
class DoneCard extends StatelessWidget {
  final Bet bet;
  final bool compact;
  const DoneCard(this.bet, {super.key, this.compact = false});

  String get _result {
    String names(List<int> ids) => joinNames(ids.map(Session.instance.nameOf));
    return '${names(bet.winnerIds)} beat ${names(bet.loserIds)}';
  }

  Widget _picture(double emojiSize) {
    final url = doneImage(bet, compact: compact);
    final plain = ColoredBox(
      color: _amber,
      child: Center(child: Text(bet.emoji ?? '🤝', style: TextStyle(fontSize: emojiSize))),
    );
    return url == null ? plain : Image.network(url, fit: BoxFit.cover, excludeFromSemantics: true, errorBuilder: (_, _, _) => plain);
  }

  @override
  Widget build(BuildContext context) => compact ? _row() : _poster();

  Widget _poster() => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: _paper,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _ink, width: 1.5),
        ),
        child: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(aspectRatio: 1, child: _picture(120)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(bet.title, style: HuddleTheme.display(30, color: _ink)),
                const SizedBox(height: 8),
                Text(_result, style: const TextStyle(color: _ink, fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                const Text('The dare', style: TextStyle(color: _inkSoft)),
                Text(bet.dare, style: const TextStyle(color: _ink, fontSize: 17)),
              ]),
            ),
          ]),
          Positioned(top: 22, right: 14, child: Transform.rotate(angle: 0.14, child: const _Stamp(34))),
        ]),
      );

  Widget _row() => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Palette.paperDeep,
          borderRadius: BorderRadius.circular(16),
          border: Border.fromBorderSide(inkSide),
        ),
        child: Row(children: [
          SizedBox.square(dimension: 104, child: _picture(40)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(bet.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: HuddleTheme.display(18)),
              const SizedBox(height: 4),
              Text(_result,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              const _Stamp(13),
            ]),
          ),
          const SizedBox(width: 12),
        ]),
      );
}

class _Stamp extends StatelessWidget {
  final double size;
  const _Stamp(this.size);
  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: size * 0.45, vertical: size * 0.28),
        decoration: BoxDecoration(
          color: _paper,
          borderRadius: BorderRadius.circular(size * 0.28),
          border: Border.all(color: Palette.danger, width: size * 0.1),
        ),
        child: Text('DONE ✓', style: HuddleTheme.display(size, color: Palette.danger)),
      );
}

/// Turns the card inside [boundary] into a picture and opens the phone's share sheet.
Future<void> shareDoneCard(GlobalKey boundary) async {
  final box = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await box.toImage(pixelRatio: 3);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final file = File('${(await getTemporaryDirectory()).path}/etp-bet.png');
  await file.writeAsBytes(png!.buffer.asUint8List());
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'image/png')]));
}
