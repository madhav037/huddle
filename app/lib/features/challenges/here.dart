import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import 'challenge_model.dart' show looksLikeUrl;

/// Where this phone is right now, as the API wants it. Asks for permission the first time.
/// Throws [ApiException] with a message to show when there is no usable position.
Future<Map<String, dynamic>> whereAmI() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) throw ApiException(0, "Turn on your phone's location and try again.");
    var allowed = await Geolocator.checkPermission();
    if (allowed == LocationPermission.denied) allowed = await Geolocator.requestPermission();
    if (allowed == LocationPermission.denied) throw ApiException(0, 'ETP needs your location to check you are there.');
    if (allowed == LocationPermission.deniedForever) {
      throw ApiException(0, "Location is blocked for ETP. Allow it in your phone's settings.");
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 25)),
    );
    return {'lat': p.latitude, 'lng': p.longitude, 'accuracy': p.accuracy, 'mocked': p.isMocked};
  } on ApiException {
    rethrow;
  } catch (_) {
    throw ApiException(0, "Couldn't find where you are. Move near a window and try again.");
  }
}

Future<void> openMaps(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

/// A place name with a pin icon; opens Maps when there is something to open.
class PlaceLine extends StatelessWidget {
  final String label;
  final Uri? url;
  const PlaceLine(this.label, this.url, {super.key});

  @override
  Widget build(BuildContext context) => url == null
      ? Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            const Icon(Icons.place_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        )
      : TextButton.icon(
          style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
          onPressed: () => openMaps(url!),
          icon: const Icon(Icons.place_outlined, size: 18),
          label: Text(label, overflow: TextOverflow.ellipsis),
        );
}

/// Names the spot I'm standing at. Pops with the name, or null when cancelled.
class SpotDialog extends StatefulWidget {
  final String? initial;
  final bool changing;
  const SpotDialog({super.key, this.initial, this.changing = false});
  @override
  State<SpotDialog> createState() => _SpotDialogState();
}

class _SpotDialogState extends State<SpotDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: Palette.paper,
        title: Text(widget.changing ? 'Change your spot?' : 'Save your spot'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text([
              'This saves where you are right now, so do it at the place itself.',
              if (widget.changing) "The new spot counts from tomorrow, and the others are told. You can't check in again today.",
              'Everyone in this challenge can see your spot on a map.',
            ].join('\n\n')),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: 80,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Name, e.g. Cult Fit',
                counterText: '',
                errorText: looksLikeUrl(_name.text) ? 'Type a name, not a link' : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: _name.text.trim().isEmpty || looksLikeUrl(_name.text) ? null : () => Navigator.pop(context, _name.text.trim()),
            child: const Text("I'm there now"),
          ),
        ],
      );
}
