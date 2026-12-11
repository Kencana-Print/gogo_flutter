import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

import '../core/utils/image_mime.dart';

/// Service upload gambar via backend (backend-mediated upload).
///
/// Backend menerima multipart/form-data lalu meneruskan file ke
/// NEO Object Storage (S3 API) — client tidak memanggil S3 langsung.
class UploadService {
  /// Upload gambar ke endpoint generik backend.
  ///
  /// [backendBaseUrl] boleh berupa:
  /// - `http://host:4000` (akan dipakai sebagai base server), atau
  /// - `http://host:4000/api` (baseUrl API GOGO seperti `Config.baseUrl`).
  ///
  /// Return: URL publik gambar yang tersimpan di object storage.
  static Future<String> uploadImage({
    required String backendBaseUrl,
    required Uint8List bytes,
    required String filename,
    String fieldName = 'file',
    String endpointPath = '/api/upload/image',
    Map<String, String>? fields,
    String? bearerToken,
  }) async {
    final uri = _buildUri(backendBaseUrl, endpointPath);
    final request = http.MultipartRequest('POST', uri);

    if (bearerToken != null && bearerToken.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $bearerToken';
    }
    if (fields != null && fields.isNotEmpty) {
      request.fields.addAll(fields);
    }

    request.files.add(
      http.MultipartFile.fromBytes(
        fieldName,
        bytes,
        filename: filename,
        // Wajib: tanpa contentType, Flutter web mengirim
        // application/octet-stream dan backend menolak sebagai non-gambar.
        contentType: imageMediaTypeFor(filename, bytes),
      ),
    );

    final http.Response response;
    try {
      final streamed = await request.send().timeout(const Duration(seconds: 45));
      response = await http.Response.fromStream(streamed);
    } catch (e) {
      throw Exception('Tidak dapat terhubung ke server upload.');
    }

    final body = _tryDecodeJson(response.body);
    if (response.statusCode == 200 || response.statusCode == 201) {
      final data = body?['data'];
      final imageUrl = (data is Map ? data['url'] : null)?.toString();
      if (imageUrl == null || imageUrl.isEmpty) {
        throw Exception('URL gambar tidak ditemukan pada respons server');
      }
      return imageUrl;
    }

    final message = body?['message']?.toString() ?? 'Gagal mengunggah gambar';
    throw Exception('$message (status ${response.statusCode})');
  }

  static Uri _buildUri(String backendBaseUrl, String endpointPath) {
    var base = backendBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    var path = endpointPath.trim();
    if (!path.startsWith('/')) path = '/$path';

    // Hindari /api/api/... ketika backendBaseUrl sudah berakhiran /api
    // dan endpointPath juga diawali /api.
    if (base.toLowerCase().endsWith('/api') && path.toLowerCase().startsWith('/api/')) {
      base = base.substring(0, base.length - 4);
    }

    return Uri.parse('$base$path');
  }

  static Map<String, dynamic>? _tryDecodeJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
