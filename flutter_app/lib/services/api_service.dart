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
    if (raw != null) currentUser = Map<String, dynamic>.from(jsonDecode(raw));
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

  static Future<dynamic> request(String path, {String method = 'GET', Map<String, dynamic>? body, bool authenticated = true}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final headers = <String, String>{'Content-Type': 'application/json', 'Accept': 'application/json'};
    if (authenticated && _token != null) headers['Authorization'] = 'Bearer $_token';
    late http.Response response;
    try {
      switch (method) {
        case 'POST': response = await http.post(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(const Duration(seconds: 20)); break;
        case 'PATCH': response = await http.patch(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(const Duration(seconds: 20)); break;
        case 'DELETE': response = await http.delete(uri, headers: headers).timeout(const Duration(seconds: 20)); break;
        default: response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 20));
      }
    } catch (_) {
      throw ApiException('Cannot reach LifeSync server. Check that the backend is running and the API address is correct.');
    }
    if (response.statusCode == 204) return null;
    dynamic decoded;
    try { decoded = jsonDecode(response.body); } catch (_) { decoded = {}; }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(decoded is Map ? (decoded['error']?.toString() ?? 'Request failed.') : 'Request failed.', statusCode: response.statusCode);
    }
    return decoded;
  }

  static Future<Map<String, dynamic>> authenticate(String mode, String name, String email, String password) async {
    final body = <String, dynamic>{'email': email.trim(), 'password': password};
    if (mode == 'register') body['name'] = name.trim();
    final result = await request('/auth/$mode', method: 'POST', body: body, authenticated: false) as Map<String, dynamic>;
    await saveSession(result);
    return result;
  }
}
