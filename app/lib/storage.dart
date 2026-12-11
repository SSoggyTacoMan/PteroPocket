import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Persists accounts. Keys live in the platform keystore (Keychain / Android
/// Keystore); if that is unavailable the store degrades to private prefs so the
/// app still works instead of locking the user out.
class Store {
  Store._();

  static final Store instance = Store._();

  static const String _accountsKey = 'pteropocket.accounts.v1';
  static const String _activeAccountKey = 'pteropocket.activeAccount.v1';

  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  SharedPreferences? _prefs;
  bool _usePrefs = false;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      await _secure.read(key: _accountsKey);
    } catch (_) {
      _usePrefs = true;
    }
  }

  Future<String?> _read(String key) async {
    if (!_usePrefs) {
      try {
        return await _secure.read(key: key);
      } catch (_) {
        _usePrefs = true;
      }
    }
    return _prefs?.getString(key);
  }

  Future<void> _write(String key, String value) async {
    if (!_usePrefs) {
      try {
        await _secure.write(key: key, value: value);
        return;
      } catch (_) {
        _usePrefs = true;
      }
    }
    final prefs = _prefs;
    if (prefs != null) await prefs.setString(key, value);
  }

  Future<void> _remove(String key) async {
    if (!_usePrefs) {
      try {
        await _secure.delete(key: key);
      } catch (_) {
        _usePrefs = true;
      }
    }
    final prefs = _prefs;
    if (prefs != null) await prefs.remove(key);
  }

  Future<List<Account>> loadAccounts() async {
    final raw = await _read(_accountsKey);
    if (raw == null || raw.isEmpty) return <Account>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <Account>[];
      return decoded
          .map((item) => Account.fromJson(asMap(item)))
          .where(
            (account) =>
                account.baseUrl.isNotEmpty && account.apiKey.isNotEmpty,
          )
          .toList();
    } on FormatException {
      return <Account>[];
    }
  }

  Future<void> saveAccounts(List<Account> accounts) => _write(
    _accountsKey,
    jsonEncode(accounts.map((account) => account.toJson()).toList()),
  );

  Future<String?> activeAccountId() => _read(_activeAccountKey);

  Future<void> setActiveAccountId(String? id) async {
    if (id == null) {
      await _remove(_activeAccountKey);
    } else {
      await _write(_activeAccountKey, id);
    }
  }

  static const String _cachePrefix = 'pteropocket.cache.';

  Future<Map<String, dynamic>?> readCache(String accountId) async {
    final raw = _prefs?.getString('$_cachePrefix$accountId');
    if (raw == null || raw.isEmpty) return null;
    try {
      return asMap(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  Future<void> writeCache(String accountId, Map<String, dynamic> data) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString('$_cachePrefix$accountId', jsonEncode(data));
  }

  Future<void> clearCache(String accountId) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.remove('$_cachePrefix$accountId');
  }

  Future<List<String>> commandHistory(String serverUuid) async {
    final raw = _prefs?.getString('pteropocket.history.$serverUuid');
    if (raw == null || raw.isEmpty) return <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String>[];
      return decoded.map((item) => item.toString()).toList();
    } on FormatException {
      return <String>[];
    }
  }

  Future<void> saveCommandHistory(
    String serverUuid,
    List<String> history,
  ) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(
      'pteropocket.history.$serverUuid',
      jsonEncode(history.take(32).toList()),
    );
  }
}
