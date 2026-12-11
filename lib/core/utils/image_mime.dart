import 'dart:typed_data';
import 'package:http_parser/http_parser.dart';

/// Menentukan MIME type gambar untuk multipart upload.
///
/// Penting: `http.MultipartFile.fromBytes` tanpa `contentType` membuat
/// Flutter web mengirim `application/octet-stream`, sehingga backend menolak
/// file sebagai "bukan gambar". Helper ini memaksa content-type yang benar.
///
/// Urutan deteksi:
/// 1. Magic bytes isi file (paling akurat).
/// 2. Ekstensi nama file.
/// 3. Fallback `image/jpeg` (hasil image_picker biasanya JPEG).
MediaType imageMediaTypeFor(String filename, Uint8List bytes) {
  return _fromMagicBytes(bytes) ??
      _fromExtension(filename) ??
      MediaType('image', 'jpeg');
}

MediaType? _fromMagicBytes(Uint8List b) {
  if (b.length >= 3 &&
      b[0] == 0xFF &&
      b[1] == 0xD8 &&
      b[2] == 0xFF) {
    return MediaType('image', 'jpeg');
  }

  const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (b.length >= png.length) {
    var cocok = true;
    for (var i = 0; i < png.length; i++) {
      if (b[i] != png[i]) {
        cocok = false;
        break;
      }
    }
    if (cocok) return MediaType('image', 'png');
  }

  if (b.length >= 6) {
    final head = String.fromCharCodes(b.sublist(0, 6));
    if (head == 'GIF87a' || head == 'GIF89a') {
      return MediaType('image', 'gif');
    }
  }

  if (b.length >= 12) {
    final riff = String.fromCharCodes(b.sublist(0, 4));
    final webp = String.fromCharCodes(b.sublist(8, 12));
    if (riff == 'RIFF' && webp == 'WEBP') {
      return MediaType('image', 'webp');
    }
  }

  // HEIC/HEIF: offset 4 = "ftyp", brand di offset 8.
  if (b.length >= 12) {
    final ftyp = String.fromCharCodes(b.sublist(4, 8));
    if (ftyp == 'ftyp') {
      final brand = String.fromCharCodes(b.sublist(8, 12)).toLowerCase();
      const heicBrands = {
        'heic', 'heix', 'hevc', 'heim', 'heis', 'hevm', 'hevs',
        'mif1', 'msf1',
      };
      if (heicBrands.contains(brand)) {
        return MediaType('image', brand == 'mif1' || brand == 'msf1' ? 'heif' : 'heic');
      }
    }
  }

  return null;
}

MediaType? _fromExtension(String filename) {
  final dot = filename.lastIndexOf('.');
  if (dot < 0 || dot == filename.length - 1) return null;
  switch (filename.substring(dot + 1).toLowerCase()) {
    case 'jpg':
    case 'jpeg':
      return MediaType('image', 'jpeg');
    case 'png':
      return MediaType('image', 'png');
    case 'webp':
      return MediaType('image', 'webp');
    case 'gif':
      return MediaType('image', 'gif');
    case 'heic':
      return MediaType('image', 'heic');
    case 'heif':
      return MediaType('image', 'heif');
    default:
      return null;
  }
}
