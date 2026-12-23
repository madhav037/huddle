import '../../core/models.dart';

// STUB — owned by the native worker. Pushes upcoming items to the home-screen widget.
class WidgetService {
  /// Called by the calendar after it loads events the viewer can see.
  static Future<void> update(List<EventView> visibleEvents) async {}
}
