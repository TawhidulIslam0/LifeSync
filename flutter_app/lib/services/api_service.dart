import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/config.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class ApiService {
  static const _tokenKey = 'lifesync_token';
  static const _userKey = 'lifesync_user';
  static String? _token;
  static Map<String, dynamic>? currentUser;

  static Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_tokenKey);
    final raw = prefs.getString(_userKey);
    if (raw != null) {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        currentUser = Map<String, dynamic>.from(decoded);
      }
    }
  }

  static Future<void> saveSession(Map<String, dynamic> data) async {
    _token = data['token'] as String;
    currentUser = Map<String, dynamic>.from(data['user'] as Map);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, _token!);
    await prefs.setString(_userKey, jsonEncode(currentUser));
  }

  static Future<void> signOut() async {
    _token = null;
    currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_userKey);
  }

  static Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    bool authenticated = true, required Map<String, String> extraHeaders,
  }) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (authenticated && _token != null) {
      headers['Authorization'] = 'Bearer $_token';
    }
    headers.addAll(extraHeaders);
    late http.Response response;
    try {
      switch (method) {
        case 'POST':
          response = await http
              .post(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(const Duration(seconds: 20));
          break;
        case 'PATCH':
          response = await http
              .patch(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(const Duration(seconds: 20));
          break;
        case 'DELETE':
          response = await http
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 20));
          break;
        default:
          response = await http
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 20));
      }
    } catch (_) {
      throw ApiException(
        'Cannot reach LifeSync server. Check that the backend is running and the API address is correct.',
      );
    }
    if (response.statusCode == 204) return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      decoded = <String, dynamic>{};
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        decoded is Map
            ? (decoded['error']?.toString() ?? 'Request failed.')
            : 'Request failed.',
        statusCode: response.statusCode,
      );
    }
    return decoded;
  }

  static Future<Map<String, dynamic>> authenticate(
    String mode,
    String name,
    String email,
    String password,
  ) async {
    final body = <String, dynamic>{
      'email': email.trim(),
      'password': password,
    };
    if (mode == 'register') body['name'] = name.trim();
    final result = await request(
      '/auth/$mode',
      method: 'POST',
      body: body,
      authenticated: false, extraHeaders: {},
    );
    final map = result is Map
        ? Map<String, dynamic>.from(result)
        : <String, dynamic>{};
    await saveSession(map);
    return map;
  }

  static Future<Map<String, dynamic>> createTask(
    Map<String, dynamic> body,
  ) async {
    final res = await request('/tasks', method: 'POST', body: body, extraHeaders: {});
    if (res is Map) {
      final map = Map<String, dynamic>.from(res);
      if (map['task'] is Map) {
        return Map<String, dynamic>.from(map['task'] as Map);
      }
      return map;
    }
    return <String, dynamic>{};
  }

  static Future<(Map<String, dynamic>, Map<String, dynamic>?)> patchTask(
    String id,
    Map<String, dynamic> body,
  ) async {
    final res = await request('/tasks/$id', method: 'PATCH', body: body, extraHeaders: {});
    if (res is Map) {
      final map = Map<String, dynamic>.from(res);
      final task = map['task'] is Map
          ? Map<String, dynamic>.from(map['task'] as Map)
          : map;
      final next = map['next_occurrence'] is Map
          ? Map<String, dynamic>.from(map['next_occurrence'] as Map)
          : (map['next'] is Map
                ? Map<String, dynamic>.from(map['next'] as Map)
                : null);
      return (task, next);
    }
    return (<String, dynamic>{}, null);
  }
}
