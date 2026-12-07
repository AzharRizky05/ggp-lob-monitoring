import '../core/services/api_client.dart';
import '../features/settings/models/company_settings.dart';

/// Repository Settings (informasi perusahaan).
/// Endpoint: /rest/v1/company_settings
class CompanyRepository {
  CompanyRepository();

  final ApiClient _api = ApiClient.instance;

  static const String _table = '/company_settings';

  /// Data perusahaan berada di satu baris saja (baris dengan id terkecil).
  /// GET /company_settings?order=id&limit=1
  Future<CompanySettings?> getCompany() async {
    final response = await _api.get(
      _table,
      query: {'select': '*', 'order': 'id', 'limit': 1},
    );

    final list = response as List;
    if (list.isEmpty) return null;

    return CompanySettings.fromMap(
      Map<String, dynamic>.from(list.first as Map),
    );
  }

  /// PATCH /company_settings?id=eq.{id}, atau POST bila belum ada baris.
  Future<void> saveCompany(CompanySettings data) async {
    final values = {
      ...data.toMap(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    try {
      if (data.id != null) {
        final updated = await _api.patch(
          _table,
          query: {'id': 'eq.${data.id}', 'select': 'id'},
          data: values,
        );

        // Kalau RLS memblokir, endpoint tidak error tapi tidak ada baris yang berubah.
        if (updated.isEmpty) {
          throw Exception(
            'Perubahan tidak tersimpan. Periksa izin (RLS) pada tabel company_settings.',
          );
        }
      } else {
        await _api.post(_table, data: values);
      }
    } on ApiException catch (e) {
      throw Exception(e.message);
    }
  }
}