import 'package:flutter/material.dart';

import '../../core/models.dart';

// STUB — owned by the calendar worker. Pops with the saved EventView (or null).
// kind: 'event' | 'plan' | 'trip'
class EventEditorScreen extends StatelessWidget {
  final EventView? existing;
  final DateTime? initialDay;
  final String kind;
  const EventEditorScreen({super.key, this.existing, this.initialDay, this.kind = 'event'});
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('New')));
}
