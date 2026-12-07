import 'package:flutter/foundation.dart';

import '../core/services/api_client.dart';
import '../core/workflows/qc_workflow.dart';
import '../features/quality_control/models/qc_model.dart';

/// Repository Quality Control.
/// Data diambil lewat endpoint: /rest/v1/quality_controls
class QcRepository {
  QcRepository();

  final ApiClient _api = ApiClient.instance;

  static const String _qc = '/quality_controls';
  static const String _batches = '/production_batches';

  /// Kolom QC + data batch + nama petugas QC (relasi)
  static const String _select =
      '*,production_batches!quality_controls_batch_id_fkey(id,batch_code,status),'
      'users!quality_controls_qc_user_fkey(full_name)';

  /// GET /quality_controls?select=...&order=inspection_date.desc
  Future<List<QcModel>> getQualityControls() async {
    final response = await _api.get(
      _qc,
      query: {'select': _select, 'order': 'inspection_date.desc'},
    );

    return (response as List)
        .map((e) => QcModel.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// GET /quality_controls?id=eq.{id}
  Future<QcModel?> getQcById(String id) async {
    final response = await _api.get(
      _qc,
      query: {'select': _select, 'id': 'eq.$id', 'limit': 1},
    );

    final list = response as List;
    if (list.isEmpty) return null;

    return QcModel.fromMap(Map<String, dynamic>.from(list.first as Map));
  }

  /// Menambah hasil QC: 1) POST quality_controls, 2) PATCH status batch.
  Future<void> createQc(QcModel qc) async {
    debugPrint("========== INSERT QC ==========");
    debugPrint(qc.toMap().toString());

    try {
      await _api.post(_qc, data: qc.toMap());

      debugPrint("QC BERHASIL DISIMPAN");

      await _updateBatchStatus(qc);

      debugPrint("SEMUA PROSES BERHASIL");
    } catch (e, s) {
      debugPrint("========== QC ERROR ==========");
      debugPrint(e.toString());
      debugPrint(s.toString());

      rethrow;
    }
  }

  /// PATCH /quality_controls?id=eq.{id}, lalu status batch mengikuti hasil QC.
  Future<void> updateQc(QcModel qc) async {
    debugPrint("========== UPDATE QC ==========");
    debugPrint(qc.toMap().toString());

    final updated = await _api.patch(
      _qc,
      query: {'id': 'eq.${qc.id}', 'select': 'id'},
      data: qc.toMap(),
    );

    // Kalau RLS memblokir, endpoint tidak error tapi tidak ada baris yang berubah.
    if (updated.isEmpty) {
      throw Exception(
        'Perubahan tidak tersimpan. Periksa izin (RLS) pada tabel quality_controls.',
      );
    }

    await _updateBatchStatus(qc);
  }

  /// PATCH /production_batches?id=eq.{batchId}
  Future<void> _updateBatchStatus(QcModel qc) async {
    String nextStatus;

    switch (qc.result.toUpperCase()) {
      case "PASSED":
        nextStatus = QcWorkflow.pass(); // "Waiting Approval"
        break;
      case "FAILED":
        nextStatus = QcWorkflow.fail(); // "QC Failed"
        break;
      default:
        nextStatus = "QC Pending";
    }

    final result = await _api.patch(
      _batches,
      query: {'id': 'eq.${qc.batchId}', 'select': '*'},
      data: {
        'status': nextStatus,
        'updated_at': DateTime.now().toIso8601String(),
      },
    );

    debugPrint(result.toString());
  }

  /// DELETE /quality_controls?id=eq.{id}
  Future<void> deleteQc(String id) async {
    await _api.delete(_qc, query: {'id': 'eq.$id', 'select': 'id'});
  }
}