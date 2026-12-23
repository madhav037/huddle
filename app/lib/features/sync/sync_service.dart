// STUB — owned by the native worker. Imports the phone's calendars
// (Google / Samsung / Apple via the OS calendar store) into POST /events/sync.
class SyncService {
  /// Called on app start; does nothing unless the user turned import on.
  static Future<void> syncIfEnabled() async {}
}
