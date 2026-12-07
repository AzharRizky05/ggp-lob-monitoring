import 'package:flutter/foundation.dart';

import '../core/services/api_client.dart';
import '../core/workflows/approval_workflow.dart';
import '../features/approval/models/approval_history_model.dart';
import '../features/approval/models/approval_model.dart';
import '../features/approval/models/production_history_model.dart';

/// Repository Approval.
/// Endpoint: production_batches, approvals, production_history,
/// quality_controls, users (/rest/v1/...)
class ApprovalRepository {
  ApprovalRepository();

  final ApiClient _api = ApiClient.instance;

  static const String _batches = '/production_batches';
  static const String _approvals = '/approvals';
  static const String _history = '/production_history';
  static const String _qc = '/quality_controls';
  static const String _users = '/users';

  /// Mengambil satu baris pertama dari hasil GET, atau null bila kosong.
  Future<Map<String, dynamic>?> _first(
    String path,
    Map<String, dynamic> query,
  ) async {
    final response = await _api.get(path, query: {...query, 'limit': 1});
    final list = response as List;
    if (list.isEmpty) return null;
    return Map<String, dynamic>.from(list.first as Map);
  }

  /// Batch yang menunggu keputusan Supervisor.
  Future<List<ApprovalModel>> getApprovalList() async {
    final batches = await _api.get(
      _batches,
      query: {
        'select': '*',
        'status': 'eq.${ApprovalWorkflow.waitingStatus}',
        'order': 'production_date.desc',
      },
    );

    final List<ApprovalModel> approvals = [];
    for (final item in batches as List) {
      final batch = Map<String, dynamic>.from(item as Map);

      final user = await _first(_users, {
        'select': 'full_name',
        'id': 'eq.${batch['operator_id']}',
      });

      final qc = await _first(_qc, {
        'select': 'id,ph,result,notes,inspection_date',
        'batch_id': 'eq.${batch['id']}',
      });

      approvals.add(
        ApprovalModel.fromMap({
          ...batch,
          'users': user,
          'quality_controls': qc,
        }),
      );
    }

    return approvals;
  }

  /// Riwayat keputusan Supervisor (Approved / Rejected) dari tabel `approvals`.
  Future<List<ApprovalHistoryModel>> getApprovalHistoryList({
    String? statusFilter,
  }) async {
    final query = <String, dynamic>{
      'select': '*',
      'order': 'approved_at.desc',
    };

    if (statusFilter != null && statusFilter != 'Semua') {
      query['approval_status'] = 'eq.$statusFilter';
    } else {
      query['approval_status'] = 'neq.Waiting';
    }

    final rows = await _api.get(_approvals, query: query);

    final List<ApprovalHistoryModel> histories = [];
    for (final item in rows as List) {
      final approval = Map<String, dynamic>.from(item as Map);

      final batch = await _first(_batches, {
        'select': 'batch_code,production_date,operator_id',
        'id': 'eq.${approval['batch_id']}',
      });

      String operatorName = '-';
      if (batch != null && batch['operator_id'] != null) {
        final operator = await _first(_users, {
          'select': 'full_name',
          'id': 'eq.${batch['operator_id']}',
        });
        operatorName = (operator?['full_name'] ?? '-').toString();
      }

      String supervisorName = '-';
      if (approval['supervisor_id'] != null) {
        final supervisor = await _first(_users, {
          'select': 'full_name',
          'id': 'eq.${approval['supervisor_id']}',
        });
        supervisorName = (supervisor?['full_name'] ?? '-').toString();
      }

      histories.add(
        ApprovalHistoryModel.fromMap({
          ...approval,
          'batch_code': batch?['batch_code'],
          'production_date': batch?['production_date'],
          'operator_name': operatorName,
          'supervisor_name': supervisorName,
        }),
      );
    }

    return histories;
  }

  /// Riwayat produksi selesai dari tabel `production_history`.
  Future<List<ProductionHistoryModel>> getProductionHistoryList() async {
    final rows = await _api.get(
      _history,
      query: {'select': '*', 'order': 'completed_at.desc'},
    );

    final List<ProductionHistoryModel> result = [];
    for (final item in rows as List) {
      final history = Map<String, dynamic>.from(item as Map);

      final batch = await _first(_batches, {
        'select': 'batch_code,operator_id',
        'id': 'eq.${history['batch_id']}',
      });

      String operatorName = '-';
      if (batch != null && batch['operator_id'] != null) {
        final operator = await _first(_users, {
          'select': 'full_name',
          'id': 'eq.${batch['operator_id']}',
        });
        operatorName = (operator?['full_name'] ?? '-').toString();
      }

      String approvedByName = '-';
      if (history['approved_by'] != null) {
        final approver = await _first(_users, {
          'select': 'full_name',
          'id': 'eq.${history['approved_by']}',
        });
        approvedByName = (approver?['full_name'] ?? '-').toString();
      }

      result.add(
        ProductionHistoryModel.fromMap({
          ...history,
          'batch_code': batch?['batch_code'],
          'operator_name': operatorName,
          'approved_by_name': approvedByName,
        }),
      );
    }

    return result;
  }

  /// APPROVE = produksi selesai:
  /// catat keputusan, ubah batch jadi Completed, masuk Production History.
  Future<void> approveBatch({
    required String batchId,
    required String supervisorId,
    String comments = '',
  }) async {
    final batch = await _getBatchWaitingApproval(batchId);

    final qc = await _first(_qc, {
      'select': 'result',
      'batch_id': 'eq.$batchId',
    });

    final now = DateTime.now().toIso8601String();

    // 1. Catat keputusan Supervisor (POST /approvals?on_conflict=batch_id)
    await _api.upsert(
      _approvals,
      onConflict: 'batch_id',
      data: {
        'batch_id': batchId,
        'supervisor_id': supervisorId,
        'approval_status': ApprovalWorkflow.approvedDecision,
        'comments': comments,
        'approved_at': now,
      },
    );

    // 2. Batch selesai (PATCH /production_batches?id=eq.{batchId})
    await _api.patch(
      _batches,
      query: {'id': 'eq.$batchId', 'select': 'id'},
      data: {
        'status': ApprovalWorkflow.approve(),
        'updated_at': now,
      },
    );

    // 3. Masuk Production History (sekali saja per batch)
    final existing = await _first(_history, {
      'select': 'id',
      'batch_id': 'eq.$batchId',
    });

    if (existing == null) {
      await _api.post(_history, data: {
        'batch_id': batchId,
        'completed_at': now,
        'approved_by': supervisorId,
        'final_volume': batch['current_volume'],
        'qc_result': qc?['result'],
        'remarks': comments,
      });
    }
  }

  /// REJECT: catat keputusan dan ubah batch jadi Rejected.
  Future<void> rejectBatch({
    required String batchId,
    required String supervisorId,
    String comments = '',
  }) async {
    await _getBatchWaitingApproval(batchId);

    final now = DateTime.now().toIso8601String();

    await _api.upsert(
      _approvals,
      onConflict: 'batch_id',
      data: {
        'batch_id': batchId,
        'supervisor_id': supervisorId,
        'approval_status': ApprovalWorkflow.rejectedDecision,
        'comments': comments,
        'approved_at': now,
      },
    );

    await _api.patch(
      _batches,
      query: {'id': 'eq.$batchId', 'select': 'id'},
      data: {
        'status': ApprovalWorkflow.reject(),
        'updated_at': now,
      },
    );
  }

  /// Memastikan batch memang masih menunggu approval
  /// (mencegah batch yang sama diproses dua kali).
  Future<Map<String, dynamic>> _getBatchWaitingApproval(String batchId) async {
    final batch = await _first(_batches, {
      'select': 'status,current_volume',
      'id': 'eq.$batchId',
    });

    if (batch == null) {
      throw Exception('Batch tidak ditemukan.');
    }
    if (batch['status'] != ApprovalWorkflow.waitingStatus) {
      throw Exception('Batch ini sudah diproses sebelumnya.');
    }

    debugPrint('Approval batch $batchId, status: ${batch['status']}');
    return batch;
  }
}