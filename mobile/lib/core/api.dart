import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

abstract class KeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

/// Encrypted storage backed by the Android Keystore / iOS Keychain.
class SecureKeyStore implements KeyStore {
  const SecureKeyStore();
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null; // unreadable (e.g. restored device): ask to sign in again
    }
  }

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> remove(String key) => _storage.delete(key: key);
}

class ApiException implements Exception {
  ApiException(this.message, [this.status]);
  final String message;
  final int? status;
  bool get isOffline => status == null;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({required this.baseUrl, required this.store, http.Client? client})
      : _http = client ?? http.Client();

  final String baseUrl;
  final KeyStore store;
  final http.Client _http;
  final ValueNotifier<bool> signedIn = ValueNotifier(false);

  String? _access;
  String? _refresh;
  Future<void>? _refreshing;

  Future<void> restore() async {
    _access = await store.read('access');
    _refresh = await store.read('refresh');
    signedIn.value = _refresh != null;
  }

  Future<void> adopt(Map<String, dynamic> tokens) async {
    _access = tokens['access_token'] as String;
    _refresh = tokens['refresh_token'] as String;
    await store.write('access', _access!);
    await store.write('refresh', _refresh!);
    signedIn.value = true;
  }

  Future<void> clearSession() async {
    _access = null;
    _refresh = null;
    await store.remove('access');
    await store.remove('refresh');
    await store.remove('trips_cache');
    signedIn.value = false;
  }

  Future<void> logout() async {
    try {
      await post('/auth/logout');
    } on ApiException {
      // Sign out on this device even if the server cannot be reached.
    }
    await clearSession();
  }

  Future<dynamic> get(String path, [Map<String, String>? query]) =>
      _call('GET', path, query: query);
  Future<dynamic> post(String path, [Object? body]) =>
      _call('POST', path, body: body);
  Future<dynamic> put(String path, Object body) =>
      _call('PUT', path, body: body);
  Future<dynamic> delete(String path) => _call('DELETE', path);

  Future<http.Response> _send(String method, String path,
      Map<String, String>? query, Object? body) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final request = http.Request(method, uri);
    if (_access != null) request.headers['Authorization'] = 'Bearer $_access';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      final streamed =
          await _http.send(request).timeout(const Duration(seconds: 20));
      return await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw ApiException('The server took too long. Please try again.');
    } catch (_) {
      throw ApiException('Cannot reach the server. Check your internet.');
    }
  }

  Future<dynamic> _call(String method, String path,
      {Map<String, String>? query, Object? body}) async {
    var response = await _send(method, path, query, body);
    const openPaths = [
      '/auth/login',
      '/auth/register',
      '/auth/reset-password'
    ];
    if (response.statusCode == 401 && !openPaths.contains(path)) {
      await _refreshOnce();
      response = await _send(method, path, query, body);
    }
    dynamic data;
    if (response.bodyBytes.isNotEmpty) {
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        data = null;
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return data;
    final detail = data is Map ? data['detail'] : null;
    throw ApiException(
        detail is String ? detail : 'Something went wrong. Please try again.',
        response.statusCode);
  }

  /// Many requests may expire together; only one refresh must run.
  Future<void> _refreshOnce() =>
      _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<void> _doRefresh() async {
    final token = _refresh;
    if (token == null) {
      await clearSession();
      throw ApiException('Please sign in again.', 401);
    }
    _access = null;
    final response = await _send(
        'POST', '/auth/refresh', null, {'refresh_token': token});
    if (response.statusCode == 200) {
      await adopt(jsonDecode(response.body) as Map<String, dynamic>);
    } else if (response.statusCode == 401) {
      await clearSession();
      throw ApiException('Please sign in again.', 401);
    } else {
      throw ApiException('Server is busy. Try again.', response.statusCode);
    }
  }
}
