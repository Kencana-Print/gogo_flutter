import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/upload_service.dart';

/// Widget reusable untuk pilih (kamera/galeri) + upload gambar ke NEO
/// Object Storage lewat backend (backend-mediated multipart upload).
class ImageUploadBox extends StatefulWidget {
  /// Base URL backend. Boleh `http://host:4000` atau `http://host:4000/api`.
  final String backendBaseUrl;
  final String? bearerToken;

  /// Dipanggil ketika upload sukses, membawa URL publik gambar.
  final void Function(String uploadedUrl)? onUploaded;

  /// Label tombol upload (default: "Upload ke NEO").
  final String uploadLabel;

  const ImageUploadBox({
    super.key,
    required this.backendBaseUrl,
    this.bearerToken,
    this.onUploaded,
    this.uploadLabel = 'Upload ke NEO',
  });

  @override
  State<ImageUploadBox> createState() => _ImageUploadBoxState();
}

class _ImageUploadBoxState extends State<ImageUploadBox> {
  final ImagePicker _picker = ImagePicker();

  Uint8List? _selectedBytes;
  String? _fileName;
  String? _uploadedUrl;
  bool _isUploading = false;
  String? _errorMessage;

  Future<void> _pickImage(ImageSource source) async {
    setState(() => _errorMessage = null);
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      final filename = picked.name.isNotEmpty ? picked.name : 'upload_image.jpg';

      if (!mounted) return;
      setState(() {
        _selectedBytes = bytes;
        _fileName = filename;
        _uploadedUrl = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Gagal memilih gambar: $e');
    }
  }

  Future<void> _uploadImage() async {
    if (_selectedBytes == null || _fileName == null || _isUploading) return;

    setState(() {
      _isUploading = true;
      _errorMessage = null;
    });

    try {
      final url = await UploadService.uploadImage(
        backendBaseUrl: widget.backendBaseUrl,
        bytes: _selectedBytes!,
        filename: _fileName!,
        bearerToken: widget.bearerToken,
      );

      if (!mounted) return;
      setState(() => _uploadedUrl = url);
      widget.onUploaded?.call(url);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _isUploading ? null : () => _pickImage(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Kamera'),
            ),
            OutlinedButton.icon(
              onPressed: _isUploading ? null : () => _pickImage(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Galeri'),
            ),
            ElevatedButton.icon(
              onPressed: (_selectedBytes != null && !_isUploading)
                  ? _uploadImage
                  : null,
              icon: _isUploading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_upload),
              label: Text(_isUploading ? 'Mengunggah...' : widget.uploadLabel),
            ),
          ],
        ),
        if (_fileName != null) ...[
          const SizedBox(height: 8),
          Text('Nama file: $_fileName', style: const TextStyle(fontSize: 12)),
        ],
        if (_selectedBytes != null) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(
              _selectedBytes!,
              height: 200,
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          ),
        ],
        if (_errorMessage != null) ...[
          const SizedBox(height: 10),
          Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
        ],
        if (_uploadedUrl != null) ...[
          const SizedBox(height: 12),
          const Text(
            'Berhasil diunggah! URL:',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          SelectableText(_uploadedUrl!, style: const TextStyle(fontSize: 12)),
        ],
      ],
    );
  }
}
