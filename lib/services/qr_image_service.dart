// File Path: sreerajp_authenticator/lib/services/qr_image_service.dart
// Author: Sreeraj P
// Description: Reads QR codes from an image file the user picks, for users who
//   cannot point the camera at the QR code (for example a Google Authenticator
//   export on the same phone). Decoding runs on the device with flutter_zxing.
//   The image is untrusted: its size is checked before it is read, and errors
//   hold codes only, never the file path or content.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_zxing/core.dart'
    show BarcodeFormat, BarcodeReader, ImageDecodeException;
import 'package:sreerajp_authenticator/services/file_picker_cleanup.dart';
import 'package:sreerajp_authenticator/utils/app_logger.dart';
import 'package:sreerajp_authenticator/utils/constants.dart';

/// Why an image could not give any QR code. The screen turns it into text.
enum QrImageErrorCode { tooLarge, unreadable, noQrCode }

class QrImageException implements Exception {
  final QrImageErrorCode code;

  const QrImageException(this.code);

  @override
  String toString() => 'QrImageException(${code.name})';
}

/// Turns the bytes of an encoded image into the texts of its QR codes.
typedef QrImageDecoder = Future<List<String>> Function(Uint8List bytes);

class QrImageService {
  QrImageService._();

  /// QR codes only, with every search strategy on (the package's defaults
  /// for photos): a photo of a screen can be tilted, small or inverted.
  static const _reader = BarcodeReader(formats: {BarcodeFormat.qrCode});

  /// Lets the user pick an image, then reads its QR codes.
  /// Returns null if the user cancelled the picker.
  /// Throws only [QrImageException].
  static Future<List<String>?> pickAndRead() async {
    try {
      final PlatformFile? picked;
      try {
        picked = await FilePicker.pickFile(type: FileType.image);
      } catch (e) {
        AppLogger.error('Failed to open the image picker', e);
        throw const QrImageException(QrImageErrorCode.unreadable);
      }
      if (picked == null) return null;
      final path = picked.path;
      if (path == null) {
        throw const QrImageException(QrImageErrorCode.unreadable);
      }
      return await readFile(File(path));
    } finally {
      await FilePickerCleanup.clearCopies();
    }
  }

  /// Checks the size of [file], then reads the QR codes in it.
  /// Returns at least one text. Throws only [QrImageException].
  static Future<List<String>> readFile(
    File file, {
    @visibleForTesting QrImageDecoder? decoder,
  }) async {
    final Uint8List bytes;
    try {
      if (await file.length() > AppConstants.qrImageMaxFileBytes) {
        throw const QrImageException(QrImageErrorCode.tooLarge);
      }
      bytes = await file.readAsBytes();
    } on QrImageException {
      rethrow;
    } catch (_) {
      // The cause is not kept: it could hold the file path.
      throw const QrImageException(QrImageErrorCode.unreadable);
    }
    return readBytes(bytes, decoder: decoder);
  }

  /// Reads the QR codes in an encoded image. Returns each different text
  /// once, in the order found. Throws only [QrImageException].
  static Future<List<String>> readBytes(
    Uint8List bytes, {
    @visibleForTesting QrImageDecoder? decoder,
  }) async {
    final List<String> found;
    try {
      found = await (decoder ?? _decode)(bytes);
    } on ImageDecodeException {
      throw const QrImageException(QrImageErrorCode.unreadable);
    } catch (e) {
      AppLogger.error('Failed to decode a QR image', e);
      throw const QrImageException(QrImageErrorCode.unreadable);
    }
    final texts = <String>[];
    for (final text in found) {
      if (text.isNotEmpty && !texts.contains(text)) texts.add(text);
    }
    if (texts.isEmpty) {
      throw const QrImageException(QrImageErrorCode.noQrCode);
    }
    return texts;
  }

  static Future<List<String>> _decode(Uint8List bytes) async {
    final barcodes = await _reader.readAll(bytes);
    return [
      for (final barcode in barcodes)
        if (barcode.isValid) barcode.text,
    ];
  }
}
