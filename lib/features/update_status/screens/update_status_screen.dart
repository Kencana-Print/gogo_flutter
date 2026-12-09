// lib/features/update_status/screens/update_status_screen.dart
//
// Daftar job yang sedang Cek In (pd_isclosed = 2). Driver memilih satu job,
// lalu menekan "Update Keterangan" untuk mengisi / merevisi pd_notedriver.

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../../core/widgets/empty_state_widget.dart';
import '../../../data/models/daftar_job_model.dart';
import '../../../data/models/user_model.dart';
import '../../job/widgets/job_list_loading.dart';
import '../../../../config.dart';

/// Harus sama dengan MAX_NOTE_DRIVER di gogo_backend/services/job.service.js
/// (kolom pd_notedriver varchar(100)).
const int _maxNoteDriver = 100;

class UpdateStatusScreen extends StatefulWidget {
  final User user;
  const UpdateStatusScreen({super.key, required this.user});

  @override
  State<UpdateStatusScreen> createState() => _UpdateStatusScreenState();
}

class _UpdateStatusScreenState extends State<UpdateStatusScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<DaftarJob> _jobList = [];
  List<DaftarJob> _filteredList = [];
  final _searchController = TextEditingController();

  /// No. permintaan yang sedang dipilih (null = belum ada).
  String? _nomorDipilih;

  DaftarJob? get _jobDipilih {
    for (final j in _jobList) {
      if (j.nomor == _nomorDipilih) return j;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _fetchJobs();
    _searchController.addListener(_filterJobs);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchJobs() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final uri = Uri.parse('${Config.baseUrl}/jobs')
          .replace(queryParameters: {'status': 'proses'}); // pd_isclosed = 2
      final response =
          await http.get(uri).timeout(const Duration(seconds: 15));
      if (!mounted) return;

      final data = json.decode(response.body);
      if (response.statusCode == 200 && data['success'] == true) {
        final List<dynamic> jobJson = data['data'];
        setState(() {
          // Jaga-jaga: hanya job Cek In, walau server mengirim status lain
          // (misal backend versi lama yang mengabaikan ?status=proses).
          _jobList = jobJson
              .map((j) => DaftarJob.fromJson(j))
              .where((j) => j.status == 'Proses')
              .toList();
          // Pilihan dilepas kalau job-nya sudah tidak Cek In lagi
          if (_jobDipilih == null) _nomorDipilih = null;
        });
        _filterJobs();
      } else {
        setState(() => _errorMessage = data['message'] ?? 'Gagal memuat data');
      }
    } on TimeoutException {
      if (mounted) {
        setState(() =>
            _errorMessage = 'Server tidak merespons. Periksa koneksi Anda.');
      }
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Terjadi kesalahan: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _filterJobs() {
    final q = _searchController.text.toLowerCase();
    setState(() {
      _filteredList = _jobList.where((job) {
        return job.nomor.toLowerCase().contains(q) ||
            job.customer.toLowerCase().contains(q) ||
            job.uraian.toLowerCase().contains(q) ||
            job.userPeminta.toLowerCase().contains(q) ||
            job.noteDriver.toLowerCase().contains(q) ||
            job.driver?.toLowerCase().contains(q) == true;
      }).toList();
    });
  }

  // ---------- Update keterangan ----------

  Future<void> _updateKeterangan() async {
    final job = _jobDipilih;
    if (job == null) return;

    // Isi awal = keterangan yang sudah tersimpan, supaya bisa direvisi
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(nomor: job.nomor, initial: job.noteDriver),
    );
    if (note == null || !mounted) return; // dibatalkan

    final messenger = ScaffoldMessenger.of(context);
    http.Response response;
    try {
      response = await http
          .put(
            Uri.parse('${Config.baseUrl}/jobs/'
                '${Uri.encodeComponent(job.nomor)}/note-driver'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({'kar_kode': widget.user.kode, 'note': note}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      // Benar-benar gagal terhubung (server mati / timeout / jaringan)
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(
        content: Text('Tidak dapat terhubung. Periksa koneksi Anda.'),
        backgroundColor: Colors.red,
      ));
      await _fetchJobs();
      return;
    }
    if (!mounted) return;

    // Server menjawab, tapi bisa saja bukan JSON (misal 404 HTML dari
    // backend versi lama yang belum punya endpoint ini).
    Map<String, dynamic>? data;
    try {
      data = json.decode(response.body) as Map<String, dynamic>;
    } catch (_) {}

    if (response.statusCode == 200 && data?['success'] == true) {
      messenger.showSnackBar(
        SnackBar(content: Text('Keterangan ${job.nomor} tersimpan.')),
      );
    } else {
      messenger.showSnackBar(SnackBar(
        content: Text(data?['message'] ??
            'Gagal menyimpan (HTTP ${response.statusCode}). '
                'Pastikan backend sudah versi terbaru.'),
        backgroundColor: Colors.red,
      ));
    }
    // Muat ulang supaya keterangan terbaru tampil (juga kalau gagal karena
    // statusnya sudah berubah).
    await _fetchJobs();
  }

  // ---------- UI ----------

  Widget _buildContent() {
    if (_isLoading) return const JobListLoading();

    if (_errorMessage != null) {
      return EmptyStateWidget(
        lottieAsset: 'assets/animations/error_animation.json',
        title: 'Oops, Terjadi Kesalahan',
        message: _errorMessage!,
        onRetry: _fetchJobs,
      );
    }

    if (_filteredList.isEmpty) {
      return EmptyStateWidget(
        lottieAsset: 'assets/animations/empty_animation.json',
        title: 'Data Tidak Ditemukan',
        message: _searchController.text.isNotEmpty
            ? 'Tidak ada pekerjaan yang cocok dengan pencarian Anda.'
            : 'Tidak ada job yang sedang Cek In.',
      );
    }

    final scheme = Theme.of(context).colorScheme;

    return RefreshIndicator(
      onRefresh: _fetchJobs,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: _filteredList.length,
        itemBuilder: (context, index) {
          final job = _filteredList[index];
          final dipilih = job.nomor == _nomorDipilih;

          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            elevation: dipilih ? 4 : 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: dipilih
                  ? BorderSide(color: scheme.primary, width: 2)
                  : BorderSide.none,
            ),
            color: dipilih ? scheme.primaryContainer.withValues(alpha: 0.4) : null,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              // Ketuk lagi untuk melepas pilihan
              onTap: () => setState(
                  () => _nomorDipilih = dipilih ? null : job.nomor),
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          dipilih
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 20,
                          color: dipilih ? scheme.primary : Colors.grey,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(job.nomor,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 16)),
                        ),
                      ],
                    ),
                    const Divider(height: 16),
                    _infoRow(Icons.business_outlined, 'Customer', job.customer),
                    _infoRow(Icons.description_outlined, 'Uraian', job.uraian),
                    _infoRow(Icons.person_outline, 'Peminta', job.userPeminta),
                    _infoRow(Icons.directions_car_outlined, 'Driver',
                        job.driver ?? '-'),
                    _infoRow(Icons.calendar_today_outlined, 'Tgl Kerja',
                        job.tglKerja),
                    _infoRow(Icons.access_time_outlined, 'Jam Kerja',
                        job.jamKerja),
                    _infoRow(
                      Icons.sticky_note_2_outlined,
                      'Keterangan Driver',
                      job.noteDriver.isEmpty ? '-' : job.noteDriver,
                      highlight: job.noteDriver.isNotEmpty,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value,
      {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey[600]),
          const SizedBox(width: 8),
          Text('$label: ', style: TextStyle(color: Colors.grey[600])),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: highlight ? Colors.blue.shade800 : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final isDriver = widget.user.isDriver;
    final job = _jobDipilih;

    String info;
    if (!isDriver) {
      info = 'Hanya driver yang boleh mengupdate keterangan status.';
    } else if (job == null) {
      info = 'Pilih salah satu no. permintaan.';
    } else {
      info = 'Dipilih: ${job.nomor}';
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(info,
                  style: TextStyle(color: Colors.grey[700], fontSize: 13)),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: (isDriver && job != null && !_isLoading)
                  ? _updateKeterangan
                  : null,
              icon: const Icon(Icons.edit_note),
              label: const Text('Update'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Update Status'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _fetchJobs,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Cari job...',
                prefixIcon: const Icon(Icons.search),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          Expanded(child: _buildContent()),
        ],
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }
}

/// Dialog isian keterangan status (maks. 100 karakter).
/// Mengembalikan teks yang disimpan, atau null kalau dibatalkan.
class _NoteDialog extends StatefulWidget {
  final String nomor;
  final String initial;
  const _NoteDialog({required this.nomor, required this.initial});

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Keterangan Status\n${widget.nomor}',
          style: const TextStyle(fontSize: 18)),
      content: SizedBox(
        width: 400,
        child: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: _maxNoteDriver,
          maxLines: 3,
          minLines: 2,
          decoration: const InputDecoration(
            hintText: 'Contoh: Sedang menunggu barang di gudang',
            border: OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
