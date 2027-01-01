import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../notify/popup_service.dart';

/// Firebase Cloud Messaging, Android only (iOS via AltStore has no push
/// entitlement). Never throws: without google-services.json it just logs.
class PushService {
  static bool _started = false;
  static bool _hooked = false;
  static String? _token;
  static final _local = FlutterLocalNotificationsPlugin();
  static const _channel = AndroidNotificationChannel('huddle', 'ETP',
      description: 'Plans, RSVPs and comments from your crew', importance: Importance.high);

  static Future<void> init() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (Session.instance.user != null) return _start();
    // Not logged in yet: register as soon as someone logs in.
    void onSession() {
      if (Session.instance.user == null) return;
      Session.instance.removeListener(onSession);
      _start();
    }

    Session.instance.addListener(onSession);
  }

  static Future<void> _start() async {
    if (_started) return;
    _started = true;
    try {
      await Firebase.initializeApp();
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission(); // shows the Android 13+ prompt
      await _local.initialize(
          settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_huddle')));
      await _local
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_channel);
      FirebaseMessaging.onMessage.listen(_showForeground);
      // Classic FCM tokens: the backend sends by token. FID registration (the replacement) needs a backend change.
      // ignore: deprecated_member_use
      fm.onTokenRefresh.listen(_register);
      // ignore: deprecated_member_use
      final token = await fm.getToken();
      if (token != null) await _register(token);
      if (!_hooked) {
        _hooked = true;
        Session.instance.beforeLogout.add(_signOut);
      }
    } catch (e) {
      _started = false; // e.g. no Firebase config in this build; try again next launch
      debugPrint('Push disabled: $e');
    }
  }

  /// Stop pushes to this phone for the old account, then wait for the next login.
  static Future<void> _signOut() async {
    final t = _token;
    _token = null;
    _started = false;
    if (t != null) await Api.instance.delete('/devices', {'token': t});
    Future(init); // runs after logout has cleared the user
  }

  /// After a password change the server forgets this phone; add it back.
  static Future<void> registerAgain() async {
    final t = _token;
    if (t != null) await _register(t);
  }

  static Future<void> _register(String token) async {
    _token = token;
    if (Session.instance.user == null) return;
    try {
      await Api.instance.post('/devices', {'token': token, 'platform': 'android'});
    } catch (e) {
      debugPrint('Device registration failed: $e');
    }
  }

  /// FCM only shows notifications itself while the app is in the background.
  static void _showForeground(RemoteMessage m) {
    if (m.data['style'] == 'popup') {
      PopupService.check(); // the app is open: show the card instead of a notification
      return;
    }
    final n = m.notification;
    if (n == null) return;
    _local.show(
      id: m.hashCode,
      title: n.title,
      body: n.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(_channel.id, _channel.name,
            channelDescription: _channel.description, importance: Importance.high, priority: Priority.high),
      ),
    );
  }
}
