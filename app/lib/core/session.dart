import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';
import 'models.dart';

/// Logged-in user + the crew (all members). Listen to rebuild on change.
class Session extends ChangeNotifier {
  Session._();
  static final instance = Session._();

  static const _storage = FlutterSecureStorage();
  static const _tokenKey = 'huddle_token';
  static const _userKey = 'huddle_user';

  User? user;
  List<User> members = [];

  bool get isAdmin => user?.isAdmin ?? false;

  User? memberById(int id) {
    if (user?.id == id) return user;
    for (final m in members) {
      if (m.id == id) return m;
    }
    return null;
  }

  Color colorOf(int userId) => memberById(userId)?.colorValue ?? const Color(0xFF888888);
  String nameOf(int userId) => memberById(userId)?.displayName ?? 'Someone';

  Future<void> restore() async {
    Api.instance.onUnauthorized = logout;
    final t = await _storage.read(key: _tokenKey);
    if (t == null) return;
    Api.instance.token = t;
    final cached = await _storage.read(key: _userKey);
    if (cached != null) user = User.fromJson(jsonDecode(cached) as Map<String, dynamic>);
    // Don't block app start on the network: Render's free server can take a minute to wake.
    refresh().catchError((Object e) async {
      // Offline or server waking up: keep the cached user; screens retry.
      if (e is ApiException && e.status == 401) await logout();
    });
  }

  Future<void> login(String username, String password) async {
    final res = await Api.instance.post('/auth/login', {'username': username.trim().toLowerCase(), 'password': password});
    Api.instance.token = res['token'] as String;
    await _storage.write(key: _tokenKey, value: Api.instance.token);
    await _setUser(res['user'] as Map<String, dynamic>);
    await refreshMembers();
  }

  /// Changing the password signs out every other device; this one continues with a new token.
  Future<void> changePassword(String current, String next) async {
    final res = await Api.instance.post('/me/password', {'current_password': current, 'new_password': next});
    final token = res['token'] as String?;
    if (token == null) return; // server not updated yet: the old token still works
    Api.instance.token = token;
    await _storage.write(key: _tokenKey, value: token);
  }

  Future<void> refresh() async {
    await _setUser(await Api.instance.get('/me') as Map<String, dynamic>);
    await refreshMembers();
  }

  Future<void> refreshMembers() async {
    final list = await Api.instance.get('/users') as List;
    members = list.map((j) => User.fromJson(j as Map<String, dynamic>)).toList();
    notifyListeners();
  }

  Future<void> updateMe(Map<String, dynamic> fields) async {
    await _setUser(await Api.instance.patch('/me', fields) as Map<String, dynamic>);
    await refreshMembers();
  }

  Future<void> _setUser(Map<String, dynamic> json) async {
    user = User.fromJson(json);
    await _storage.write(key: _userKey, value: jsonEncode(json));
    notifyListeners();
  }

  /// Cleanup that needs the old token (unregister push, clear widget). Errors are ignored.
  final List<Future<void> Function()> beforeLogout = [];

  Future<void>? _loggingOut;

  /// Runs once at a time: the cleanup below can itself get a 401, which asks to log out again.
  Future<void> logout() => _loggingOut ??= _logout().whenComplete(() => _loggingOut = null);

  Future<void> _logout() async {
    for (final hook in beforeLogout) {
      try {
        await hook();
      } catch (_) {}
    }
    Api.instance.token = null;
    user = null;
    members = [];
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userKey);
    notifyListeners();
  }
}
