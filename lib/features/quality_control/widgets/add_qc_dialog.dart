import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/batch_provider.dart';
import '../../../providers/qc_provider.dart';
import '../models/qc_model.dart';

class AddQcDialog extends StatefulWidget {
  const AddQcDialog({super.key});

  @override
  State<AddQcDialog> createState() => _AddQcDialogState();
}

class _AddQcDialogState extends State<AddQcDialog> {
  final _formKey = GlobalKey<FormState>();

  final _phController = TextEditingController();
  final _densityController = TextEditingController();
  final _colorController = TextEditingController();
  final _odorController = TextEditingController();
  final _nutrientController = TextEditingController();
  final _labController = TextEditingController();
  final _scoreController = TextEditingController();
  final _notesController = TextEditingController();

  String? _selectedBatchId;
  String _selectedResult = "Passed";

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Selalu muat ulang supaya daftar batch yang menunggu QC terbaru.
      context.read<BatchProvider>().loadBatches();
    });
  }

  @override
  void dispose() {
    _phController.dispose();
    _densityController.dispose();
    _colorController.dispose();
    _odorController.dispose();
    _nutrientController.dispose();
    _labController.dispose();
    _scoreController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  // ---------------- Validasi ----------------

  double? _parse(String value) =>
      double.tryParse(value.trim().replaceAll(',', '.'));

  String? _validateRequired(String? value, String label) {
    if (value == null || value.trim().isEmpty) return "$label wajib diisi";
    return null;
  }

  String? _validatePh(String? value) {
    if (value == null || value.trim().isEmpty) return "pH wajib diisi";
    final number = _parse(value);
    if (number == null) return "Masukkan angka yang valid";
    if (number < 0 || number > 14) return "pH harus antara 0 dan 14";
    return null;
  }

  String? _validateDensity(String? value) {
    if (value == null || value.trim().isEmpty) return "Density wajib diisi";
    final number = _parse(value);
    if (number == null) return "Masukkan angka yang valid";
    if (number <= 0) return "Density harus lebih dari 0";
    return null;
  }

  String? _validateScore(String? value) {
    if (value == null || value.trim().isEmpty) return "QC Score wajib diisi";
    final number = int.tryParse(value.trim());
    if (number == null) return "Masukkan bilangan bulat";
    if (number < 0 || number > 100) return "Isi antara 0 sampai 100";
    return null;
  }

  InputDecoration _decoration(String label, {String? helper}) {
    return InputDecoration(
      labelText: label,
      helperText: helper,
      border: const OutlineInputBorder(),
    );
  }

  // ---------------- Simpan ----------------

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final batchId = _selectedBatchId;
    if (batchId == null) return;

    final auth = context.read<AuthProvider>();
    final qcProvider = context.read<QcProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final profile = auth.userProfile;
    if (profile == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text("User tidak ditemukan.")),
      );
      return;
    }

    final qc = QcModel(
      id: const Uuid().v4(),
      batchId: batchId,
      qcUser: profile.id,
      inspectionDate: DateTime.now(),
      ph: _parse(_phController.text)!,
      density: _parse(_densityController.text)!,
      color: _colorController.text.trim(),
      odor: _odorController.text.trim(),
      nutrientContent: _nutrientController.text.trim(),
      laboratoryResult: _labController.text.trim(),
      qcScore: int.parse(_scoreController.text.trim()),
      result: _selectedResult,
      notes: _notesController.text.trim(),
    );

    final success = await qcProvider.createQc(qc);

    if (!mounted) return;

    if (success) {
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text("Data QC berhasil disimpan.")),
      );
    } else {
      final error = qcProvider.errorMessage?.replaceFirst('Exception: ', '');
      messenger.showSnackBar(
        SnackBar(content: Text(error ?? "Gagal menyimpan data.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final batchProvider = context.watch<BatchProvider>();

    final availableBatch = batchProvider.batches.where((e) {
      return e.status.trim().toLowerCase() == "qc pending";
    }).toList();

    // Pilihan hanya dipakai kalau batch itu masih ada di daftar.
    final selectedBatch =
        availableBatch.any((b) => b.id == _selectedBatchId) ? _selectedBatchId : null;

    return AlertDialog(
      title: const Text("Input Hasil Quality Control"),
      content: SizedBox(
        width: 650,
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedBatch,
                  hint: const Text("Pilih batch"),
                  decoration: _decoration(
                    "Batch Produksi",
                    helper: availableBatch.isEmpty
                        ? "Tidak ada batch yang menunggu pemeriksaan QC."
                        : null,
                  ),
                  items: availableBatch
                      .map(
                        (batch) => DropdownMenuItem(
                          value: batch.id,
                          child: Text(batch.batchCode),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _selectedBatchId = value),
                  validator: (value) =>
                      value == null ? "Pilih batch terlebih dahulu" : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: auth.userProfile?.fullName ?? "",
                  enabled: false,
                  decoration: _decoration("Petugas QC"),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _phController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: _decoration("pH", helper: "Isi antara 0 sampai 14"),
                  validator: _validatePh,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _densityController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: _decoration("Density"),
                  validator: _validateDensity,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _colorController,
                  decoration: _decoration("Color"),
                  validator: (value) => _validateRequired(value, "Color"),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _odorController,
                  decoration: _decoration("Odor"),
                  validator: (value) => _validateRequired(value, "Odor"),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nutrientController,
                  maxLines: 2,
                  decoration: _decoration("Nutrient Content"),
                  validator: (value) =>
                      _validateRequired(value, "Nutrient Content"),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _labController,
                  maxLines: 2,
                  decoration: _decoration("Laboratory Result"),
                  validator: (value) =>
                      _validateRequired(value, "Laboratory Result"),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _scoreController,
                  keyboardType: TextInputType.number,
                  decoration: _decoration("QC Score", helper: "Isi antara 0 sampai 100"),
                  validator: _validateScore,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _selectedResult,
                  decoration: _decoration("QC Result"),
                  items: const [
                    DropdownMenuItem(value: "Passed", child: Text("Passed")),
                    DropdownMenuItem(value: "Failed", child: Text("Failed")),
                  ],
                  onChanged: (value) =>
                      setState(() => _selectedResult = value ?? _selectedResult),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _notesController,
                  maxLines: 3,
                  decoration: _decoration("Notes (opsional)"),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text("Batal"),
        ),
        Consumer<QcProvider>(
          builder: (context, provider, _) {
            return FilledButton.icon(
              icon: const Icon(Icons.save),
              label: Text(provider.loading ? "Menyimpan..." : "Simpan"),
              onPressed: provider.loading ? null : _save,
            );
          },
        ),
      ],
    );
  }
}