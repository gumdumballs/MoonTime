import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class ApiException implements Exception {
  final int? status;
  final String message;
  ApiException(this.status, this.message);

  /// True when the server could not be reached (offline) rather than rejecting the request.
  bool get isNetwork => status == null;

  @override
  String toString() => message;
}

/// Thin REST client. The bearer token lives in the platform keystore (Keychain / Keystore).
class ApiClient {
  ApiClient({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  final _secure = const FlutterSecureStorage();
  static const _tokenKey = 'moontime_token';
  String? _token;

  Future<bool> restoreSession() async {
    _token = await _secure.read(key: _tokenKey);
    return _token != null;
  }

  Future<void> _setToken(String? t) async {
    _token = t;
    if (t == null) {
      await _secure.delete(key: _tokenKey);
    } else {
      await _secure.write(key: _tokenKey, value: t);
    }
  }

  Future<void> logout() => _setToken(null);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    try {
      final r = await call().timeout(const Duration(seconds: 12));
      if (r.statusCode >= 200 && r.statusCode < 300) return r;
      throw ApiException(r.statusCode, _errorText(r));
    } on SocketException {
      throw ApiException(null, 'No internet connection');
    } on TimeoutException {
      throw ApiException(null, 'The server took too long to respond');
    } on http.ClientException {
      throw ApiException(null, 'Could not reach the MoonTime server');
    }
  }

  String _errorText(http.Response r) {
    try {
      final body = jsonDecode(r.body);
      final detail = body['detail'];
      if (detail is String) return detail;
      if (detail is List && detail.isNotEmpty) {
        final msg = (detail.first['msg'] ?? 'Invalid input').toString();
        return msg.replaceFirst('Value error, ', '');
      }
    } catch (_) {}
    return 'Request failed (${r.statusCode})';
  }

  Uri _u(String path, [Map<String, String>? q]) => Uri.parse('$apiBaseUrl$path').replace(queryParameters: q);

  Future<dynamic> get(String path, [Map<String, String>? q]) async =>
      jsonDecode((await _send(() => _http.get(_u(path, q), headers: _headers))).body);

  Future<dynamic> post(String path, Object body) async {
    final r = await _send(() => _http.post(_u(path), headers: _headers, body: jsonEncode(body)));
    return r.body.isEmpty ? null : jsonDecode(r.body);
  }

  Future<dynamic> put(String path, Object body) async =>
      jsonDecode((await _send(() => _http.put(_u(path), headers: _headers, body: jsonEncode(body)))).body);

  Future<dynamic> patch(String path, Object body) async =>
      jsonDecode((await _send(() => _http.patch(_u(path), headers: _headers, body: jsonEncode(body)))).body);

  Future<void> delete(String path) async => _send(() => _http.delete(_u(path), headers: _headers));

  Future<({Uint8List bytes, String filename})> postForFile(String path, Object body) async {
    final r = await _send(() => _http.post(_u(path), headers: _headers, body: jsonEncode(body)));
    final cd = r.headers['content-disposition'] ?? '';
    final match = RegExp(r'filename="([^"]+)"').firstMatch(cd);
    return (bytes: r.bodyBytes, filename: match?.group(1) ?? 'moontime-report');
  }

  // ---------------- auth
  Future<void> login(String email, String password) async {
    final j = await post('/auth/login', {'email': email, 'password': password});
    await _setToken(j['access_token'] as String);
  }

  Future<void> register(String name, String email, String password) async {
    final j = await post('/auth/register', {'name': name, 'email': email, 'password': password});
    await _setToken(j['access_token'] as String);
  }
}
