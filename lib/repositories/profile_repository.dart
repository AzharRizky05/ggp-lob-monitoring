import 'package:dio/dio.dart';

import '../core/config/api_config.dart';
import '../core/services/api_client.dart';

/// Repository Profile.
/// Endpoint: /rest/v1/users, /auth/v1/token, /auth/v1/user
class ProfileRepository {
  ProfileRepository();

  final ApiClient _api = ApiClient.instance;

  final Dio _authDio = Dio(
    BaseOptions(
      baseUrl: ApiConfig.authUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      headers: {
        'apikey': ApiConfig.anonKey,
        'Content-Type': 'application/json',
      },
    ),
  );

  /// Tanggal akun dibuat (kolom users.created_at).
  /// GET /users?select=created_at&id=eq.{userId}
  Future<DateTime?> getJoinedDate(String userId) async {
    final response = await _api.get(
      '/users',
      query: {'select': 'created_at', 'id': 'eq.$userId', 'limit': 1},
    );

    final list = response as List;
    if (list.isEmpty) return null;

    final row = list.first as Map;
    return DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
  }

  /// PATCH /users?id=eq.{userId}
  Future<void> updateProfile({
    required String userId,
    required String fullName,
    String? phone,
  }) async {
    try {
      final updated = await _api.patch(
        '/users',
        query: {'id': 'eq.$userId', 'select': 'id'},
        data: {
          'full_name': fullName,
          'phone': phone,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
      );

      // Kalau RLS memblokir, endpoint tidak error tapi tidak ada baris yang berubah.
      if (updated.isEmpty) {
        throw Exception(
          'Perubahan tidak tersimpan. Periksa izin (RLS) pada tabel users.',
        );
      }
    } on ApiException catch (e) {
      throw Exception(e.message);
    }
  }

  /// Memverifikasi password lama (POST /auth/v1/token),
  /// lalu menggantinya dengan yang baru (PUT /auth/v1/user).
  Future<void> changePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) async {
    String accessToken;

    try {
      final response = await _authDio.post(
        '/token',
        queryParameters: {'grant_type': 'password'},
        data: {'email': email, 'password': currentPassword},
      );
      accessToken = response.data['access_token'] as String;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 400 || status == 401) {
        throw Exception('Password saat ini salah.');
      }
      throw Exception('Tidak dapat terhubung ke server. Periksa koneksi internet.');
    }

    try {
      await _authDio.put(
        '/user',
        data: {'password': newPassword},
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );
    } on DioException catch (e) {
      final body = e.response?.data;
      final message = body is Map
          ? (body['msg'] ?? body['message'] ?? body['error_description'] ??
                  'Gagal mengubah password.')
              .toString()
          : 'Gagal mengubah password.';
      throw Exception(message);
    }
  }
}