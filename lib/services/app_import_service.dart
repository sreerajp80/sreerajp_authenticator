// File Path: sreerajp_authenticator/lib/services/app_import_service.dart
// Author: Sreeraj P
// Description: Imports accounts from another authenticator app's export file
// (Aegis or 2FAS). Picks the file, detects its format, and reads its accounts.
// All input is untrusted.

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:pointycastle/export.dart';
import 'package:sreerajp_authenticator/models/import_entry.dart';
import 'package:sreerajp_authenticator/services/aegis_import_service.dart';
import 'package:sreerajp_authenticator/services/file_picker_cleanup.dart';
import 'package:sreerajp_authenticator/services/two_fas_import_service.dart';
import 'package:sreerajp_authenticator/utils/constants.dart';

enum AppImportFormat { aegis, twoFas }

enum AppImportErrorCode {
  /// The file is not an Aegis or 2FAS export.
  unknownFormat,

  /// The password is wrong (or missing for an encrypted file).
  wrongPassword,

  /// The file looks like an export, but its content is broken.
  damaged,

  /// The file, or the number of accounts in it, is above the limits.
  tooLarge,

  /// The export holds no accounts.
  noAccounts,

  /// An encrypted Aegis vault with no password slot (fingerprint only).
  noPasswordSlot,
}

/// The import failed. Holds a code only, never file content, so it is safe
/// to log.
class AppImportException implements Exception {
  final AppImportErrorCode code;

  const AppImportException(this.code);

  @override
  String toString() => 'AppImportException(${code.name})';
}

/// A file that was read and recognised, but whose accounts are not read yet.
class AppImportFile {
  final AppImportFormat format;
  final bool needsPassword;
  final Map<String, dynamic> _json;

  const AppImportFile._(this.format, this.needsPassword, this._json);
}

class AppImportService {
  AppImportService._();

  /// Lets the user pick a file, then reads and recognises it.
  /// Returns null if the user cancelled the picker.
  /// Throws only [AppImportException].
  static Future<AppImportFile?> pickAndRead() async {
    // Aegis uses .json and 2FAS uses .2fas. Android's picker does not know the
    // .2fas type, so any file is allowed and the content decides.
    // The picker's cached copy is read fully into memory by readFile, then
    // deleted: a plain export holds every secret key as readable text.
    try {
      final picked = await FilePicker.pickFile(type: FileType.any);
      if (picked == null) return null;
      final path = picked.path;
      if (path == null) {
        throw const AppImportException(AppImportErrorCode.unknownFormat);
      }
      return await readFile(File(path));
    } finally {
      await FilePickerCleanup.clearCopies();
    }
  }

  /// Checks the size of [file], then reads and recognises it.
  static Future<AppImportFile> readFile(File file) async {
    final Uint8List bytes;
    try {
      if (await file.length() > AppConstants.appImportMaxFileBytes) {
        throw const AppImportException(AppImportErrorCode.tooLarge);
      }
      bytes = await file.readAsBytes();
    } on AppImportException {
      rethrow;
    } catch (_) {
      // The cause is not kept: it could hold the file path or content.
      throw const AppImportException(AppImportErrorCode.unknownFormat);
    }
    final outcome = await Isolate.run(() => _guard(() => parseBytes(bytes)));
    return outcome.unwrap();
  }

  /// Reads the accounts of [file]. Decryption is slow, so it runs in a
  /// background isolate. Throws only [AppImportException].
  static Future<List<ImportEntry>> readEntries(
    AppImportFile file, {
    String? password,
  }) async {
    final outcome = await Isolate.run(
      () => _guard(() => readEntriesSync(file, password: password)),
    );
    return outcome.unwrap();
  }

  /// Recognises the file's format. Throws only [AppImportException].
  @visibleForTesting
  static AppImportFile parseBytes(Uint8List bytes) {
    final Object? decoded;
    try {
      var text = utf8.decode(bytes);
      if (text.startsWith('﻿')) text = text.substring(1);
      decoded = jsonDecode(text);
    } catch (_) {
      throw const AppImportException(AppImportErrorCode.unknownFormat);
    }
    if (decoded is! Map<String, dynamic>) {
      throw const AppImportException(AppImportErrorCode.unknownFormat);
    }
    if (AegisImportService.looksLikeAegis(decoded)) {
      return AppImportFile._(
        AppImportFormat.aegis,
        AegisImportService.isEncrypted(decoded),
        decoded,
      );
    }
    if (TwoFasImportService.looksLikeTwoFas(decoded)) {
      return AppImportFile._(
        AppImportFormat.twoFas,
        TwoFasImportService.isEncrypted(decoded),
        decoded,
      );
    }
    throw const AppImportException(AppImportErrorCode.unknownFormat);
  }

  /// Reads the accounts of [file] on the current isolate.
  /// Throws only [AppImportException].
  @visibleForTesting
  static List<ImportEntry> readEntriesSync(
    AppImportFile file, {
    String? password,
  }) {
    if (file.needsPassword && (password == null || password.isEmpty)) {
      throw const AppImportException(AppImportErrorCode.wrongPassword);
    }
    try {
      final entries = switch (file.format) {
        AppImportFormat.aegis => AegisImportService.readEntries(
          file._json,
          password: password,
        ),
        AppImportFormat.twoFas => TwoFasImportService.readEntries(
          file._json,
          password: password,
        ),
      };
      if (entries.isEmpty) {
        throw const AppImportException(AppImportErrorCode.noAccounts);
      }
      return entries;
    } on AppImportException {
      rethrow;
    } catch (_) {
      // Any other error means bad content. The cause is not kept, because it
      // could hold decrypted data.
      throw const AppImportException(AppImportErrorCode.damaged);
    }
  }

  // ─── Helpers shared by the Aegis and 2FAS readers ──────────────────────────

  /// AES-256-GCM decryption with a 128-bit tag at the end of [cipherAndTag]
  /// and no extra data. Returns null if the key is wrong or the data was
  /// changed.
  static Uint8List? gcmDecrypt(
    Uint8List key,
    Uint8List nonce,
    Uint8List cipherAndTag,
  ) {
    if (key.length != AppConstants.aesKeySize ||
        nonce.isEmpty ||
        cipherAndTag.length < 16) {
      return null;
    }
    try {
      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)),
        );
      return cipher.process(cipherAndTag);
    } catch (_) {
      return null;
    }
  }

  /// Decodes a hex string. Throws [AppImportException] (damaged) if invalid.
  static Uint8List hexDecode(Object? value) {
    if (value is! String || value.length.isOdd) {
      throw const AppImportException(AppImportErrorCode.damaged);
    }
    final out = Uint8List(value.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      final byte = int.tryParse(value.substring(i * 2, i * 2 + 2), radix: 16);
      if (byte == null) {
        throw const AppImportException(AppImportErrorCode.damaged);
      }
      out[i] = byte;
    }
    return out;
  }

  /// Decodes standard Base64. Throws [AppImportException] (damaged) if
  /// invalid.
  static Uint8List base64Decode(Object? value) {
    if (value is! String) {
      throw const AppImportException(AppImportErrorCode.damaged);
    }
    try {
      return base64.decode(base64.normalize(value.trim()));
    } catch (_) {
      throw const AppImportException(AppImportErrorCode.damaged);
    }
  }

  /// Decodes UTF-8 JSON that came out of a decryption.
  static Object? decodeJson(Uint8List bytes) {
    try {
      return jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const AppImportException(AppImportErrorCode.damaged);
    }
  }

  static void checkSalt(Uint8List salt) {
    if (salt.length < AppConstants.appImportMinSaltBytes ||
        salt.length > AppConstants.appImportMaxSaltBytes) {
      throw const AppImportException(AppImportErrorCode.damaged);
    }
  }

  static void checkAccountCount(int count) {
    if (count > AppConstants.appImportMaxAccounts) {
      throw const AppImportException(AppImportErrorCode.tooLarge);
    }
  }

  /// A JSON field as a String, or null if missing. [onWrongShape] is called
  /// when the field is there but is not a String.
  static String? text(Map map, String key, void Function() onWrongShape) {
    final value = map[key];
    if (value == null || value is String) return value as String?;
    onWrongShape();
    return null;
  }

  /// A JSON field as an int, or null if missing.
  static int? integer(Map map, String key, void Function() onWrongShape) {
    final value = map[key];
    if (value == null) return null;
    if (value is int) return value;
    if (value is double && value == value.roundToDouble() && value.isFinite) {
      return value.toInt();
    }
    onWrongShape();
    return null;
  }

  static _Outcome<T> _guard<T>(T Function() body) {
    try {
      return _Outcome.value(body());
    } on AppImportException catch (e) {
      return _Outcome.error(e.code);
    } catch (_) {
      return const _Outcome.error(AppImportErrorCode.damaged);
    }
  }
}

/// The result of work done in a background isolate: a value or an error code.
/// Only plain data crosses back, never an exception that could hold content.
class _Outcome<T> {
  final T? value;
  final AppImportErrorCode? error;

  const _Outcome.value(T this.value) : error = null;

  const _Outcome.error(AppImportErrorCode this.error) : value = null;

  T unwrap() {
    final code = error;
    if (code != null) throw AppImportException(code);
    return value as T;
  }
}
