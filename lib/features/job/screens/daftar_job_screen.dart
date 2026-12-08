// lib/features/job/screens/daftar_job_screen.dart

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../../core/widgets/empty_state_widget.dart';
import '../../../data/models/daftar_job_model.dart';
import 'daftar_job_detail_screen.dart';
import '../widgets/job_list_loading.dart';
import '../../../../config.dart';

class DaftarJobScreen extends StatefulWidget {
  const DaftarJobScreen({super.key});

  @override
  State<DaftarJobScreen> createState() => _DaftarJobScreenState();
}

class _DaftarJobScreenState extends State<DaftarJobScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<DaftarJob> _jobList = [];
  List<DaftarJob> _filteredList = [];
  final _searchController = TextEditingController();

  /// Pilihan filter status (key dikirim ke API, label untuk tampilan).
  static const Map<String, String> _opsiStatus = {
    'belum': 'Belum',
    'proses': 'Proses',
    'close': 'Close',
    'batal': 'Batal',
  };

  /// Status yang dipilih di combobox; baru diterapkan saat tombol refresh.
  String _statusDipilih = 'belum';

  /// Status dari data yang sedang tampil.
  String _statusTampil = 'belum';

  /// Filter tanggal: tampilkan pd_tglkerja >= tanggal ini. Default 30 hari
  /// ke belakang. Seperti status, baru diterapkan saat tombol refresh.
  DateTime _tglDipilih =
      DateUtils.dateOnly(DateTime.now()).subtract(const Duration(days: 30));

  /// true kalau server memotong data (Close/Batal dibatasi N terbaru).
  bool _terpotong = false;
  int? _batas;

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

    final status = _statusDipilih;

    try {
      final uri = Uri.parse('${Config.baseUrl}/jobs').replace(queryParameters: {
        'status': status,
        'dari': DateFormat('yyyy-MM-dd').format(_tglDipilih),
      });
      final response =
          await http.get(uri).timeout(const Duration(seconds: 15));

      if (mounted) {
        final data = json.decode(response.body);
        if (response.statusCode == 200 && data['success'] == true) {
          List<dynamic> jobJson = data['data'];
          setState(() {
            _jobList =
                jobJson.map((json) => DaftarJob.fromJson(json)).toList();
            _statusTampil = status;
            _terpotong = data['terpotong'] == true;
            _batas = data['batas'] as int?;
          });
          _filterJobs(); // terapkan ulang teks pencarian yang sedang diisi
        } else {
          setState(
              () => _errorMessage = data['message'] ?? 'Gagal memuat data');
        }
      }
    } on TimeoutException {
      if (mounted) {
        setState(() =>
            _errorMessage = 'Server tidak merespons. Periksa koneksi Anda.');
      }
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Terjadi kesalahan: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _filterJobs() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      _filteredList = _jobList.where((job) {
        return job.nomor.toLowerCase().contains(query) ||
            job.customer.toLowerCase().contains(query) ||
            job.uraian.toLowerCase().contains(query) ||
            job.status.toLowerCase().contains(query) ||
            job.userPeminta.toLowerCase().contains(query) ||
            job.driver?.toLowerCase().contains(query) == true;
      }).toList();
    });
  }

  Future<void> _pilihTanggal() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _tglDipilih,
      firstDate: DateTime(2019),
      lastDate: DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 365)),
      helpText: 'Tampilkan Tgl Kerja mulai',
    );
    // Hanya menyimpan pilihan; data baru dimuat saat refresh
    if (picked != null && mounted) {
      setState(() => _tglDipilih = DateUtils.dateOnly(picked));
    }
  }

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'belum':
        return Colors.blueGrey;
      case 'proses':
        return Colors.orange.shade700;
      case 'close':
        return Colors.green;
      case 'batal':
        return Colors.red.shade700;
      default:
        return Colors.grey;
    }
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const JobListLoading();
    }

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
            : 'Tidak ada job ${_opsiStatus[_statusTampil]} dengan Tgl Kerja '
                'mulai tanggal tersebut.',
      );
    }

    final list = RefreshIndicator(
      onRefresh: _fetchJobs,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 80),
        itemCount: _filteredList.length,
        itemBuilder: (context, index) {
          final job = _filteredList[index];
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            elevation: 2,
            shadowColor: Colors.black.withOpacity(0.1),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => DaftarJobDetailScreen(job: job),
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(job.nomor,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        Chip(
                          label: Text(
                            job.status,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12),
                          ),
                          backgroundColor: _getStatusColor(job.status),
                          padding: const EdgeInsets.symmetric(horizontal: 8.0),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          labelPadding:
                              const EdgeInsets.symmetric(horizontal: 2),
                        ),
                      ],
                    ),
                    const Divider(height: 16),
                    _buildInfoRow(
                        Icons.business_outlined, 'Customer', job.customer),
                    _buildInfoRow(
                        Icons.description_outlined, 'Uraian', job.uraian),
                    _buildInfoRow(Icons.flag_outlined, 'Tipe', job.tipeJadwal),
                    _buildInfoRow(
                        Icons.person_outline, 'Peminta', job.userPeminta),
                    _buildInfoRow(Icons.directions_car_outlined, 'Driver',
                        job.driver ?? '-'),
                    _buildInfoRow(Icons.calendar_today_outlined, 'Tgl Kerja',
                        job.tglKerja),
                    _buildInfoRow(
                        Icons.access_time_outlined, 'Jam Kerja', job.jamKerja),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (!_terpotong) return list;

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.amber.shade100,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Menampilkan ${_batas ?? ''} job ${_opsiStatus[_statusTampil]} '
            'terbaru saja. Pencarian hanya di data yang tampil.',
            style: const TextStyle(fontSize: 12),
          ),
        ),
        Expanded(child: list),
      ],
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey[600]),
          const SizedBox(width: 8),
          Text('$label: ', style: TextStyle(color: Colors.grey[600])),
          Expanded(
              child: Text(value,
                  style: const TextStyle(fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Daftar Job')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: _pilihTanggal,
                    borderRadius: BorderRadius.circular(12),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Tgl Kerja ≥',
                        isDense: true,
                        suffixIcon: const Icon(Icons.calendar_today, size: 18),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(DateFormat('dd/MM/yyyy').format(_tglDipilih)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _statusDipilih,
                    decoration: InputDecoration(
                      labelText: 'Status',
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    items: _opsiStatus.entries
                        .map((e) => DropdownMenuItem(
                            value: e.key, child: Text(e.value)))
                        .toList(),
                    // Hanya menyimpan pilihan; data baru dimuat saat refresh
                    onChanged: (v) {
                      if (v != null) setState(() => _statusDipilih = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _isLoading ? null : _fetchJobs,
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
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
    );
  }
}
