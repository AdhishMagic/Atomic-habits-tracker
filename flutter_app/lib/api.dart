import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

typedef Json = Map<String, dynamic>;

class BinaryResponse {
  final List<int> bytes;
  final String filename;
  final String? archiveId;
  final int? archiveCount;
  const BinaryResponse({
    required this.bytes,
    required this.filename,
    this.archiveId,
    this.archiveCount,
  });
}

class ApiException implements Exception {
  final int status;
  final String message;
  const ApiException(this.status, this.message);
  @override
  String toString() => message;
}

abstract class TrackerApi {
  Future<bool> restoreSession();
  Future<void> login(String email, String password);
  Future<void> logout();
  Future<Json> request(String method, String path, [Json? body]);
  Future<BinaryResponse> download(String method, String path, [Json? body]);
}

class CloudflareApi implements TrackerApi {
  static const _host = 'atomic-habit-tracker.balaadhish-cbe.workers.dev';
  static const _storageKey = 'atomic_habit_native_session_v1';
  final FlutterSecureStorage _storage;
  final HttpClient _http;
  String? _token;
  CloudflareApi({FlutterSecureStorage? storage, HttpClient? http})
    : _storage = storage ?? const FlutterSecureStorage(),
      _http =
          http ??
          (HttpClient()..connectionTimeout = const Duration(seconds: 15));

  @override
  Future<bool> restoreSession() async {
    _token = await _storage.read(key: _storageKey);
    return _token != null;
  }

  @override
  Future<void> login(String email, String password) async {
    final result = await _send('POST', '/api/native/v1/login', {
      'email': email.trim(),
      'password': password,
    }, authenticated: false);
    final token = result['access_token'];
    if (token is! String ||
        !RegExp(r'^n1\.[A-Za-z0-9_-]{43}$').hasMatch(token)) {
      throw const ApiException(502, 'The server returned an invalid session.');
    }
    // Never store the password; the revocable token is stored using the OS's secure storage.
    await _storage.write(key: _storageKey, value: token);
    _token = token;
  }

  @override
  Future<void> logout() async {
    try {
      if (_token != null) await _send('POST', '/api/native/v1/logout', null);
    } finally {
      _token = null;
      await _storage.delete(key: _storageKey);
    }
  }

  @override
  Future<Json> request(String method, String path, [Json? body]) {
    _validatePath(path);
    return _send(method, '/api/native/v1/tracker$path', body);
  }

  @override
  Future<BinaryResponse> download(String method, String path, [Json? body]) {
    _validatePath(path);
    return _download(method, '/api/native/v1/tracker$path', body);
  }

  void _validatePath(String path) {
    if (!path.startsWith('/') || path.contains('..') || path.contains('?')) {
      throw ArgumentError('Invalid tracker path');
    }
  }

  Future<BinaryResponse> _download(
    String method,
    String path,
    Json? body,
  ) async {
    if (_token == null) {
      throw const ApiException(401, 'Please sign in again.');
    }
    final req = await _http
        .openUrl(method, Uri.https(_host, path))
        .timeout(const Duration(seconds: 20));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.acceptHeader, '*/*');
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final response = await req.close().timeout(const Duration(seconds: 30));
    final bytes = await response.fold<List<int>>(
      <int>[],
      (all, part) => all..addAll(part),
    );
    if (response.statusCode == 401) {
      _token = null;
      await _storage.delete(key: _storageKey);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      Json result = {};
      try {
        final parsed = jsonDecode(utf8.decode(bytes));
        if (parsed is Json) result = parsed;
      } on FormatException {
        // The status code remains the source of truth for non-JSON failures.
      }
      throw ApiException(
        response.statusCode,
        result['error'] is String
            ? result['error']
            : 'Could not download the workbook. Try again.',
      );
    }
    final disposition = response.headers.value('content-disposition') ?? '';
    final filename =
        RegExp(
          r'filename="([A-Za-z0-9._-]{1,120})"',
        ).firstMatch(disposition)?.group(1) ??
        'atomic-habit.xlsx';
    return BinaryResponse(
      bytes: bytes,
      filename: filename,
      archiveId: response.headers.value('x-archive-id'),
      archiveCount: int.tryParse(
        response.headers.value('x-archive-count') ?? '',
      ),
    );
  }

  Future<Json> _send(
    String method,
    String path,
    Json? body, {
    bool authenticated = true,
  }) async {
    if (authenticated && _token == null) {
      throw const ApiException(401, 'Please sign in again.');
    }
    final uri = Uri.https(_host, path);
    final req = await _http
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 20));
    req.followRedirects =
        false; // credentials must never be forwarded to another origin
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (authenticated) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final response = await req.close().timeout(const Duration(seconds: 30));
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 30));
    Json result = {};
    try {
      final parsed = jsonDecode(text);
      if (parsed is Json) result = parsed;
    } on FormatException {
      // Non-JSON responses are not considered successful.
    }
    if (response.statusCode == 401 && authenticated) {
      _token = null;
      await _storage.delete(key: _storageKey);
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        result.isEmpty) {
      final fallback = response.statusCode == 404
          ? 'Native API is not deployed yet.'
          : 'Could not complete the request. Try again.';
      throw ApiException(
        response.statusCode,
        result['error'] is String ? result['error'] : fallback,
      );
    }
    return result;
  }
}
