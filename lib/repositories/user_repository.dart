import 'package:dio/dio.dart';

import '../core/config/api_config.dart';
import '../core/services/api_client.dart';
import '../features/users/models/user_model.dart';

/// Repository User Management.
/// Endpoint: users, roles (/rest/v1/...) dan signup (/auth/v1/signup).
class UserRepository {
  UserRepository();

  final ApiClient _api = ApiClient.instance;

  /// Klien terpisah untuk endpoint signup, tanpa token Administrator,
  /// supaya sesi Administrator yang sedang login tidak tergantikan.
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

  /// GET /users?select=...&order=full_name
  Future<List<UserModel>> getUsers() async {
    final response = await _api.get(
      '/users',
      query: {
        'select': 'id,auth_id,full_name,email,phone,role_id,is_active,created_at,'
            'roles!users_role_id_fkey(role_name)',
        'order': 'full_name',
      },
    );

    return (response as List)
        .map((e) => UserModel.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// GET /roles?select=id,role_name&order=id
  Future<List<RoleOption>> getRoles() async {
    final response = await _api.get(
      '/roles',
      query: {'select': 'id,role_name', 'order': 'id'},
    );

    return (response as List)
        .map(
          (e) => RoleOption(
            id: (e['id'] as num).toInt(),
            name: (e['role_name'] ?? '').toString(),
          ),
        )
        .toList();
  }

  /// Membuat akun login, lalu menyimpan profilnya di tabel users.
  Future<void> createUser({
    required String fullName,
    required String email,
    required String password,
    String? phone,
    required int roleId,
    required bool isActive,
  }) async {
    final authId = await _signUp(
      email: email,
      password: password,
      fullName: fullName,
    );

    try {
      // POST /users?on_conflict=auth_id
      await _api.upsert(
        '/users',
        onConflict: 'auth_id',
        data: {
          'auth_id': authId,
          'full_name': fullName,
          'email': email,
          'phone': phone,
          'role_id': roleId,
          'is_active': isActive,
        },
      );
    } on ApiException catch (e) {
      throw Exception(
        'Akun login sudah dibuat, tetapi profil gagal disimpan: ${e.message}',
      );
    }
  }

  /// PATCH /users?id=eq.{id}
  Future<void> updateUser({
    required String id,
    required String fullName,
    String? phone,
    required int roleId,
    required bool isActive,
  }) async {
    try {
      final updated = await _api.patch(
        '/users',
        query: {'id': 'eq.$id', 'select': 'id'},
        data: {
          'full_name': fullName,
          'phone': phone,
          'role_id': roleId,
          'is_active': isActive,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
      );

      if (updated.isEmpty) {
        throw Exception(
          'Perubahan tidak tersimpan. Periksa izin (RLS) pada tabel users.',
        );
      }
    } on ApiException catch (e) {
      throw Exception(e.message);
    }
  }

  /// POST /auth/v1/signup
  Future<String> _signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    try {
      final response = await _authDio.post(
        '/signup',
        data: {
          'email': email,
          'password': password,
          'data': {'full_name': fullName},
        },
      );

      final body = response.data;
      final user = (body is Map && body['user'] is Map) ? body['user'] : body;
      final id = user is Map ? user['id'] : null;

      if (id == null) {
        throw Exception('Akun login tidak berhasil dibuat.');
      }
      return id.toString();
    } on DioException catch (e) {
      final body = e.response?.data;
      final message = body is Map
          ? (body['msg'] ??
                  body['error_description'] ??
                  body['message'] ??
                  'Gagal membuat akun login.')
              .toString()
          : 'Gagal membuat akun login.';
      throw Exception(_translateAuthError(message));
    }
  }

  String _translateAuthError(String message) {
    final lower = message.toLowerCase();

    if (lower.contains('already registered') || lower.contains('already exists')) {
      return 'Email sudah terdaftar.';
    }
    if (lower.contains('rate limit')) {
      return 'Batas pengiriman email Supabase tercapai. Matikan "Confirm email" di pengaturan Authentication, atau coba lagi nanti.';
    }
    if (lower.contains('password')) {
      return 'Password tidak memenuhi syarat (minimal 6 karakter).';
    }
    return message;
  }
}