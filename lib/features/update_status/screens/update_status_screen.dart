// lib/features/update_status/screens/update_status_screen.dart
//
// Daftar job yang sedang Cek In (pd_isclosed = 2). Driver memilih satu job,
// lalu menekan "Update Keterangan" untuk mengisi / merevisi pd_notedriver.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../../../core/utils/image_mime.dart';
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
  bool _isSaving = false;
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
    if (job == null || _isSaving) return;

    // Isi awal = keterangan yang sudah tersimpan, supaya bisa direvisi.
    // Foto (opsional) bisa diambil dari kamera / galeri di dalam dialog.
    final result = await showDialog<_NoteResult>(
      context: context,
      builder: (_) => _NoteDialog(
        nomor: job.nomor,
        initial: job.noteDriver,
        // Foto yang sudah tersimpan (kalau ada) ikut ditampilkan di dialog.
        existingPhotoUrl: job.photo.isEmpty
            ? null
            : _photoDisplayUrl(job.photo, job.noteDriverTime),
      ),
    );
    if (result == null || !mounted) return; // dibatalkan

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSaving = true);

    try {
      http.Response response;
      try {
        response = await http
            .put(
              Uri.parse('${Config.baseUrl}/jobs/'
                  '${Uri.encodeComponent(job.nomor)}/note-driver'),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({'kar_kode': widget.user.kode, 'note': result.note}),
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

      if (!(response.statusCode == 200 && data?['success'] == true)) {
        messenger.showSnackBar(SnackBar(
          content: Text(data?['message'] ??
              'Gagal menyimpan (HTTP ${response.statusCode}). '
                  'Pastikan backend sudah versi terbaru.'),
          backgroundColor: Colors.red,
        ));
        // Muat ulang supaya keterangan terbaru tampil (juga kalau gagal karena
        // statusnya sudah berubah).
        await _fetchJobs();
        return;
      }

      // Keterangan tersimpan -> unggah foto hanya kalau ada foto BARU.
      // Kalau isinya sama dengan foto tersimpan (mis. memilih file yang sama),
      // tidak perlu upload / menimpa object di NEO.
      String? photoError;
      var photoUpdated = false;
      var photoUnchanged = false;
      if (result.imageBytes != null) {
        photoUnchanged = await _isSameAsExistingPhoto(job, result.imageBytes!);
        if (!photoUnchanged) {
          photoError = await _uploadPhoto(
            job.nomor,
            result.imageBytes!,
            result.imageName ?? 'foto.jpg',
          );
          photoUpdated = photoError == null;
        }
      }
      if (!mounted) return;

      if (photoError != null) {
        messenger.showSnackBar(SnackBar(
          content: Text('Keterangan tersimpan, tetapi foto gagal diunggah: '
              '$photoError'),
          backgroundColor: Colors.orange.shade800,
          duration: const Duration(seconds: 5),
        ));
      } else {
        messenger.showSnackBar(SnackBar(
          content: Text(photoUpdated
              ? 'Keterangan dan foto ${job.nomor} tersimpan (foto diperbarui).'
              : photoUnchanged
                  ? 'Keterangan ${job.nomor} tersimpan. Foto tidak berubah.'
                  : 'Keterangan ${job.nomor} tersimpan.'),
        ));
      }
      await _fetchJobs();
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// True kalau [bytes] identik dengan foto yang sudah tersimpan untuk job.
  /// Gagal mengambil foto lama dianggap "berbeda" supaya foto tetap dikirim.
  Future<bool> _isSameAsExistingPhoto(DaftarJob job, Uint8List bytes) async {
    if (job.photo.isEmpty) return false;
    try {
      final url = _photoDisplayUrl(job.photo, job.noteDriverTime);
      final response =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return false;

      final existing = response.bodyBytes;
      if (existing.length != bytes.length) return false;
      for (var i = 0; i < existing.length; i++) {
        if (existing[i] != bytes[i]) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Unggah foto keterangan ke server. Return null kalau berhasil,
  /// atau pesan error kalau gagal.
  Future<String?> _uploadPhoto(
      String nomor, Uint8List bytes, String filename) async {
    try {
      final uri = Uri.parse(
          '${Config.baseUrl}/jobs/${Uri.encodeComponent(nomor)}/photo');
      final request = http.MultipartRequest('POST', uri);
      request.fields['kar_kode'] = widget.user.kode;
      request.files.add(
        http.MultipartFile.fromBytes(
          'foto',
          bytes,
          filename: filename,
          // Wajib: tanpa contentType, Flutter web mengirim
          // application/octet-stream dan backend menolak sebagai non-gambar.
          contentType: imageMediaTypeFor(filename, bytes),
        ),
      );

      final streamed =
          await request.send().timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamed);

      Map<String, dynamic>? data;
      try {
        data = json.decode(response.body) as Map<String, dynamic>;
      } catch (_) {}

      if (response.statusCode == 200 && data?['success'] == true) return null;
      return data?['message'] ??
          'Gagal mengunggah foto (HTTP ${response.statusCode}).';
    } catch (_) {
      return 'Tidak dapat terhubung ke server.';
    }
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
                    _infoRow(Icons.calendar_today_outlined, 'Tgl/Jam Kerja',
                        _tglJamKerja(job)),
                    _infoRow(
                      Icons.sticky_note_2_outlined,
                      'Keterangan Driver',
                      job.noteDriver.isEmpty ? '-' : job.noteDriver,
                      highlight: job.noteDriver.isNotEmpty,
                    ),
                    _infoRow(
                      Icons.schedule_outlined,
                      'Jam Ket.Driver',
                      job.noteDriverTime.isEmpty ? '-' : job.noteDriverTime,
                    ),
                    if (job.photo.isNotEmpty)
                      _photoRow(job.photo, job.noteDriverTime),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// "dd-mm-yyyy HH:mm:ss" (sama dengan Jam Ket.Driver). Bagian yang kosong
  /// (pd_tglkerja / pd_jamkerja NULL) dilewati; keduanya kosong -> '-'.
  String _tglJamKerja(DaftarJob job) {
    final s = [job.tglKerja.trim(), job.jamKerja.trim()]
        .where((e) => e.isNotEmpty)
        .join(' ');
    return s.isEmpty ? '-' : s;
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

  /// URL yang dipakai untuk menampilkan foto.
  ///
  /// Foto baru tersimpan sebagai URL NEO (bucket bisa private), jadi untuk
  /// ditampilkan lewat backend proxy `/api/upload/file` — ini juga menghindari
  /// masalah CORS pada Flutter web. Foto lama (nama file lokal) tetap memakai
  /// static `/api/uploads`.
  String _photoDisplayUrl(String value, String version) {
    final v = version.isEmpty ? '1' : version;
    final isRemote = value.startsWith('http://') || value.startsWith('https://');
    final baseUrl = isRemote
        ? '${Config.baseUrl}/upload/file?url=${Uri.encodeComponent(value)}'
        : '${Config.baseUrl}/uploads/$value';
    final separator = baseUrl.contains('?') ? '&' : '?';
    return '$baseUrl${separator}v=${Uri.encodeComponent(v)}';
  }

  /// Thumbnail foto keterangan terbaru; ketuk untuk melihat ukuran penuh.
  /// [version] dipakai sebagai cache-buster karena nama file bisa tetap sama
  /// (no. permintaan.jpg) sehingga foto baru akan menimpa foto lama.
  Widget _photoRow(String filename, String version) {
    final url = _photoDisplayUrl(filename, version);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.photo_camera_outlined, size: 16, color: Colors.grey[600]),
          const SizedBox(width: 8),
          Text('Foto: ', style: TextStyle(color: Colors.grey[600])),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => _showPhoto(url),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.network(
                url,
                width: 64,
                height: 64,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 64,
                  height: 64,
                  color: Colors.grey.shade200,
                  child: const Icon(Icons.broken_image_outlined, size: 20),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showPhoto(String url) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: InteractiveViewer(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Foto tidak dapat dimuat.'),
                ),
          ),
        ),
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
              onPressed: (isDriver && job != null && !_isLoading && !_isSaving)
                  ? _updateKeterangan
                  : null,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.edit_note),
              label: Text(_isSaving ? 'Menyimpan...' : 'Update'),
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

/// Hasil dialog keterangan: teks + foto opsional (dari kamera/galeri).
class _NoteResult {
  final String note;
  final Uint8List? imageBytes;
  final String? imageName;

  const _NoteResult({required this.note, this.imageBytes, this.imageName});
}

/// Dialog isian keterangan status (maks. 100 karakter) + foto opsional.
/// Mengembalikan [_NoteResult], atau null kalau dibatalkan.
class _NoteDialog extends StatefulWidget {
  final String nomor;
  final String initial;

  /// URL tampilan foto yang sudah tersimpan di server (null = belum ada).
  final String? existingPhotoUrl;

  const _NoteDialog({
    required this.nomor,
    required this.initial,
    this.existingPhotoUrl,
  });

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);
  final ImagePicker _picker = ImagePicker();

  Uint8List? _imageBytes;
  String? _imageName;
  bool _isPicking = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_isPicking) return;
    setState(() => _isPicking = true);
    try {
      // Kompres di sisi picker supaya upload cepat (seperti form Check Out).
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 70,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _imageName = picked.name;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal memilih foto.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  void _clearPickedImage() {
    setState(() {
      _imageBytes = null;
      _imageName = null;
    });
  }

  /// Lihat foto yang sudah tersimpan dalam ukuran penuh.
  void _showExistingPhoto(String url) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: InteractiveViewer(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Foto tidak dapat dimuat.'),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Keterangan Status\n${widget.nomor}',
          style: const TextStyle(fontSize: 18)),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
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
              const SizedBox(height: 4),
              const Text('Foto (opsional)',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              if (_imageBytes != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(
                    _imageBytes!,
                    height: 160,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                Row(
                  children: [
                    Text(
                      '${(_imageBytes!.length / 1024).toStringAsFixed(0)} KB • foto baru',
                      style: TextStyle(color: Colors.grey[600], fontSize: 12),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: _isPicking ? null : _clearPickedImage,
                      icon: const Icon(Icons.undo, size: 18),
                      label: Text(widget.existingPhotoUrl != null
                          ? 'Batalkan ganti'
                          : 'Hapus foto'),
                    ),
                  ],
                ),
                if (widget.existingPhotoUrl != null)
                  Text(
                    'Foto tersimpan akan ditimpa dengan foto baru ini saat disimpan.',
                    style: TextStyle(
                        color: Colors.orange.shade800, fontSize: 12),
                  ),
              ] else if (widget.existingPhotoUrl != null) ...[
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _showExistingPhoto(widget.existingPhotoUrl!),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      widget.existingPhotoUrl!,
                      height: 160,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        height: 160,
                        width: double.infinity,
                        color: Colors.grey.shade200,
                        alignment: Alignment.center,
                        child: const Text('Foto tersimpan tidak dapat dimuat.'),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Text('Foto tersimpan',
                        style:
                            TextStyle(color: Colors.grey[700], fontSize: 12)),
                    const Spacer(),
                    Text('Ketuk untuk lihat ukuran penuh',
                        style:
                            TextStyle(color: Colors.grey[600], fontSize: 11)),
                  ],
                ),
              ] else
                Container(
                  height: 100,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'Belum ada foto',
                    style: TextStyle(
                        color: Colors.grey[600], fontWeight: FontWeight.w600),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          _isPicking ? null : () => _pickImage(ImageSource.camera),
                      icon: _isPicking
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.photo_camera_outlined, size: 18),
                      label: const Text('KAMERA'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          _isPicking ? null : () => _pickImage(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('GALERI'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(_NoteResult(
            note: _controller.text.trim(),
            imageBytes: _imageBytes,
            imageName: _imageName,
          )),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
