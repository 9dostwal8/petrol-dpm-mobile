import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class StationApiService {
  static const String baseUrl = 'https://smart-fuelsystem.com/gasoline/station_app_api.php';
  static const Duration _timeout = Duration(seconds: 20);

  static Future<String> _getOrCreateDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    String? deviceId = prefs.getString('gasoline_device_id');
    if (deviceId == null || deviceId.isEmpty) {
      final rnd = Random.secure();
      final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
      deviceId = base64UrlEncode(bytes);
      await prefs.setString('gasoline_device_id', deviceId);
    }
    return deviceId;
  }

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('gasoline_token');
  }

  static Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('gasoline_token');
    await prefs.remove('gasoline_station');
  }

  static Map<String, dynamic> _parseJson(http.Response res) {
    final body = res.body.trim();
    if (!body.startsWith('{') && !body.startsWith('[')) {
      throw Exception('سێرڤەر وەڵامی دروستی نەدایەوە. تکایە ئینتەرنێتەکەت بپشکنە.');
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> login(String username, String password) async {
    final deviceId = await _getOrCreateDeviceId();
    final res = await http
        .post(
          Uri.parse('$baseUrl?action=login'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'username': username,
            'password': password,
            'device_id': deviceId,
          }),
        )
        .timeout(_timeout);

    final data = _parseJson(res);
    if (res.statusCode == 200 && data['status'] == 'success') {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('gasoline_token', data['token'] ?? '');
      if (data['station'] != null) {
        await prefs.setString('gasoline_station', jsonEncode(data['station']));
      }
    }
    return data;
  }

  static Future<Map<String, dynamic>> getDashboard() async {
    final token = await getToken();
    if (token == null || token.isEmpty) {
      return {'status': 'unauthorized', 'message': 'تکایە سەرەتا بچۆ ژوورەوە'};
    }
    final res = await http
        .get(
          Uri.parse('$baseUrl?action=dashboard'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        )
        .timeout(_timeout);

    if (res.statusCode == 401) {
      await clearSession();
      return {'status': 'unauthorized', 'message': 'کاتی چوونەژوورەوەکەت تەواو بووە'};
    }
    return _parseJson(res);
  }

  static Future<Map<String, dynamic>> checkEligibility({
    required String vehicleType,
    String plateNumber = '',
    String cardNo = '',
  }) async {
    final token = await getToken();
    final res = await http
        .post(
          Uri.parse('$baseUrl?action=check_eligibility'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${token ?? ''}',
          },
          body: jsonEncode({
            'vehicle_type': vehicleType,
            'plate_number': plateNumber.trim(),
            'card_no': cardNo.trim(),
          }),
        )
        .timeout(_timeout);

    if (res.statusCode == 401) {
      await clearSession();
      return {'status': 'unauthorized', 'message': 'کاتی چوونەژوورەوەکەت تەواو بووە'};
    }
    return _parseJson(res);
  }

  static Future<Map<String, dynamic>> distribute({
    required String vehicleType,
    required double liters,
    String plateNumber = '',
    String cardNo = '',
    String notes = '',
  }) async {
    final token = await getToken();
    final res = await http
        .post(
          Uri.parse('$baseUrl?action=distribute'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${token ?? ''}',
          },
          body: jsonEncode({
            'vehicle_type': vehicleType,
            'liters': liters,
            'plate_number': plateNumber.trim(),
            'card_no': cardNo.trim(),
            'notes': notes.trim(),
          }),
        )
        .timeout(_timeout);

    if (res.statusCode == 401) {
      await clearSession();
      return {'status': 'unauthorized', 'message': 'کاتی چوونەژوورەوەکەت تەواو بووە'};
    }
    return _parseJson(res);
  }

  static Future<Map<String, dynamic>> getHistory() async {
    final token = await getToken();
    final res = await http
        .get(
          Uri.parse('$baseUrl?action=history'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${token ?? ''}',
          },
        )
        .timeout(_timeout);

    if (res.statusCode == 401) {
      await clearSession();
      return {'status': 'unauthorized', 'message': 'کاتی چوونەژوورەوەکەت تەواو بووە'};
    }
    return _parseJson(res);
  }

  static Future<void> logout() async {
    final token = await getToken();
    if (token != null && token.isNotEmpty) {
      try {
        await http
            .post(
              Uri.parse('$baseUrl?action=logout'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
    await clearSession();
  }
}
