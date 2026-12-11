// lib/state/auth_service.dart
import 'package:flutter/foundation.dart';

import '../db/app_db.dart';
import '../services/api_client.dart';
import 'sync.dart';

/// Нэвтрэлтийн төлөв.
///
/// • Сервертэй горим (апп-д): бүртгэл, нэвтрэлтийг Travel MN API шалгана.
///   Нууц үг серверт bcrypt hash хэлбэрээр хадгалагдаж, апп JWT токен авна.
///   Нэвтэрсний дараа хэрэглэгчийн өгөгдлийг серверээс татна.
/// • Локал горим (тест, сервергүй): хэрэглэгчид Hive санд хадгалагдана.
///
/// Бүртгэлгүй и-мэйлээр анхны нууц үгээр (зочин) нэвтэрч болно.
class AuthService extends ChangeNotifier {
  AuthService({ApiClient? client}) : _api = client ?? api;

  static const defaultPassword = 'Mobile317';

  final ApiClient _api;
  bool _loggedIn = false;
  String? _email;
  String? _name;
  String _role = 'user';
  Map<String, dynamic>? _remoteSubscription;
  String? lastError; // сүүлийн серверийн алдааны мессеж
  String _guestPassword = defaultPassword; // локал горимын зочин

  bool get loggedIn => _loggedIn;
  String? get email => _email;
  bool get isAdmin => _role == 'admin';

  /// Серверээс ирсэн Premium захиалга (локал горимд null).
  Map<String, dynamic>? get remoteSubscription => _remoteSubscription;

  /// Мэндчилгээнд харуулах нэр.
  String get displayName => _name ?? _email?.split('@').first ?? 'Аялагч';

  Map<String, dynamic> get _users => AppDb.readMap('users');

  Map<String, dynamic>? _user(String email) =>
      (_users[email.toLowerCase()] as Map?)?.cast<String, dynamic>();

  /// Серверээс ирсэн {token, user} хариугаар нэвтэрсэн төлөвт орно.
  Future<void> _signIn(Map<String, dynamic> res) async {
    _api.token = res['token'] as String;
    applyUser((res['user'] as Map).cast<String, dynamic>(), notify: false);
    _loggedIn = true;
    await pullUserData();
    notifyListeners(); // router-ийн redirect дахин ажиллана
  }

  /// Серверийн хэрэглэгчийн мэдээллийг (нэр, эрх, захиалга) шинэчилнэ.
  void applyUser(Map<String, dynamic> user, {bool notify = true}) {
    _email = user['email'] as String?;
    _name = user['name'] as String?;
    _role = user['role'] as String? ?? 'user';
    _remoteSubscription = (user['subscription'] as Map?)
        ?.cast<String, dynamic>();
    if (notify) notifyListeners();
  }

  Future<bool> login(String email, String password) async {
    lastError = null;
    if (_api.enabled) {
      try {
        final res = await _api.post('/api/auth/login', {
          'email': email,
          'password': password,
        });
        await _signIn((res as Map).cast<String, dynamic>());
        return true;
      } on ApiException catch (e) {
        lastError = e.message;
        return false;
      }
    }
    // локал горим: сервертэй холбогдохыг 1 секундын хүлээлтээр дуурайлгана
    await Future<void>.delayed(const Duration(seconds: 1));
    final user = _user(email);
    _loggedIn = user != null
        ? password == user['password']
        : password == _guestPassword;
    _email = _loggedIn ? email : null;
    final savedName = user == null ? null : user['name'] as String?;
    _name = _loggedIn ? savedName : null;
    notifyListeners();
    return _loggedIn;
  }

  /// Шинэ хэрэглэгч бүртгэнэ. Алдаа гарвал мессежийг буцаана.
  Future<String?> register(String name, String email, String password) async {
    if (_api.enabled) {
      try {
        final res = await _api.post('/api/auth/register', {
          'name': name,
          'email': email,
          'password': password,
        });
        await _signIn((res as Map).cast<String, dynamic>());
        return null;
      } on ApiException catch (e) {
        return e.message;
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final key = email.toLowerCase();
    if (_users.containsKey(key)) return 'Энэ и-мэйл бүртгэлтэй байна';
    await AppDb.write('users', {
      ..._users,
      key: {'name': name, 'password': password},
    });
    _loggedIn = true;
    _email = email;
    _name = name;
    notifyListeners();
    return null;
  }

  /// Нууц үг солих. Одоогийн нууц үг буруу бол false буцаана.
  /// Нэвтрэлтийн төлөв өөрчлөгдөхгүй тул notifyListeners дуудахгүй.
  Future<bool> changePassword(String current, String next) async {
    if (_api.enabled) {
      try {
        await _api.post('/api/auth/password', {
          'current': current,
          'next': next,
        });
        return true;
      } on ApiException {
        return false;
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final email = _email;
    final user = email == null ? null : _user(email);
    if (user == null) {
      if (current != _guestPassword) return false;
      _guestPassword = next;
      return true;
    }
    if (current != user['password']) return false;
    await AppDb.write('users', {
      ..._users,
      email!.toLowerCase(): {...user, 'password': next},
    });
    return true;
  }

  /// Системээс гарах.
  void logout() {
    if (_api.signedIn) {
      _api.post('/api/logout').catchError((Object _) => null); // лог-д бичнэ
      _api.token = null;
      clearUserData(); // дараагийн хэрэглэгчид өмнөхийн өгөгдөл харагдахгүй
    }
    _loggedIn = false;
    _email = null;
    _name = null;
    _role = 'user';
    _remoteSubscription = null;
    notifyListeners();
  }
}

/// Апп даяар ашиглах нэг AuthService.
final auth = AuthService();
