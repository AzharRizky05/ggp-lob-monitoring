import '../core/services/api_client.dart';
import '../core/workflows/operator_workflow.dart';
import '../features/monitoring/models/monitoring_model.dart';

/// Repository Production Monitoring.
/// Data diambil lewat endpoint: /rest/v1/production_logs
class MonitoringRepository {
  MonitoringRepository();

  final ApiClient _api = ApiClient.instance;

  static const String _logs = '/production_logs';
  static const String _batches = '/production_batches';

  /// Kolom log + data batch + nama operator (relasi bertingkat)
  static const String _select =
      '*,production_batches!production_logs_batch_id_fkey('
      'id,batch_code,status,operator_id,'
      'users!production_batches_operator_id_fkey(full_name))';

  /// GET /production_logs?select=...&order=recorded_at.desc
  Future<List<MonitoringModel>> getMonitoring() async {
    final response = await _api.get(
      _logs,
      query: {'select': _select, 'order': 'recorded_at.desc'},
    );

    return (response as List)
        .map((e) => MonitoringModel.fromMap(
              Map<String, dynamic>.from(e as Map),
            ))
        .toList();
  }

  /// GET /production_logs?id=eq.{id}
  Future<MonitoringModel?> getMonitoringById(String id) async {
    final response = await _api.get(
      _logs,
      query: {'select': _select, 'id': 'eq.$id', 'limit': 1},
    );

    final list = response as List;
    if (list.isEmpty) return null;

    return MonitoringModel.fromMap(
      Map<String, dynamic>.from(list.first as Map),
    );
  }

  /// Menambah monitoring. Tiga langkah:
  /// 1) GET status batch, 2) POST log, 3) PATCH status batch.
  Future<void> createMonitoring(MonitoringModel monitoring) async {
    // 1. ambil status batch sekarang = tahap produksi yang sedang dicatat
    final batchRes = await _api.get(
      _batches,
      query: {
        'select': 'status',
        'id': 'eq.${monitoring.batchId}',
        'limit': 1,
      },
    );

    final batchList = batchRes as List;
    if (batchList.isEmpty) {
      throw Exception('Batch tidak ditemukan.');
    }

    final currentStatus = batchList.first['status'].toString();

    // 2. simpan monitoring beserta tahapnya
    await _api.post(_logs, data: {
      ...monitoring.toMap(),
      'stage': currentStatus,
    });

    // 3. hitung status berikutnya
    final nextStatus = OperatorWorkflow.nextStatus(currentStatus);

    // 4. update status batch + volume terakhir
    await _api.patch(
      _batches,
      query: {'id': 'eq.${monitoring.batchId}', 'select': 'id'},
      data: {
        'status': nextStatus,
        'current_volume': monitoring.volume,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
    );
  }

  /// PATCH /production_logs?id=eq.{id}
  Future<void> updateMonitoring(MonitoringModel monitoring) async {
    final updated = await _api.patch(
      _logs,
      query: {'id': 'eq.${monitoring.id}', 'select': 'id'},
      data: monitoring.toMap(),
    );

    // Kalau RLS memblokir, endpoint tidak error tapi tidak ada baris yang berubah.
    if (updated.isEmpty) {
      throw Exception(
        'Perubahan tidak tersimpan. Periksa izin (RLS) pada tabel production_logs.',
      );
    }
  }

  /// DELETE /production_logs?id=eq.{id}
  Future<void> deleteMonitoring(String id) async {
    await _api.delete(_logs, query: {'id': 'eq.$id', 'select': 'id'});
  }
}