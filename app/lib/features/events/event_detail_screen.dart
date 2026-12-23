import 'package:flutter/material.dart';

// STUB — owned by the calendar worker. Entry point used by other features:
// Navigator.push(context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: id)))
class EventDetailScreen extends StatelessWidget {
  final int eventId;
  const EventDetailScreen({super.key, required this.eventId});
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Event')));
}
