// File Path: sreerajp_authenticator/lib/services/aegis_import_service.dart
// Author: Sreeraj P
// Description: Reads an Aegis vault export (plain or password-protected).
// Format: docs/vault.md and docs/decrypt.py in the Aegis repository.
// All input is untrusted.

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:sreerajp_authenticator/models/import_entry.dart';
import 'package:sreerajp_authenticator/services/app_import_service.dart';
import 'package:sreerajp_authenticator/services/import_entry_builder.dart';
import 'package:sreerajp_authenticator/utils/constants.dart';

/// Aegis vault layout:
/// `{version, header: {slots, params}, db}`. In a plain vault `db` is an
/// object and `slots`/`params` are null. In an encrypted vault `db` is Base64
/// text: AES-256-GCM with a master key. Each password slot (type 1) holds the
/// master key, encrypted with a key made by scrypt from the password.
class AegisImportService {
  AegisImportService._();

  static const int _passwordSlotType = 1;
  static const int _scryptKeyLength = 32;

  static bool looksLikeAegis(Map<String, dynamic> json) =>
      json['header'] is Map &&
      json.containsKey('db') &&
      (json['db'] is Map || json['db'] is String);

  static bool isEncrypted(Map<String, dynamic> json) => json['db'] is String;

  /// Throws only [AppImportException] for a whole-file problem. A bad account
  /// becomes an [ImportEntry] with a problem.
  static List<ImportEntry> readEntries(
    Map<String, dynamic> json, {
    String? password,
  }) {
    final db = json['db'];
    if (db is Map) return _readDb(db);

    if (password == null || password.isEmpty) {
      throw const AppImportException(AppImportErrorCode.wrongPassword);
    }
    final header = json['header'];
    if (header is! Map) throw _damaged;
    final params = header['params'];
    if (params is! Map) throw _damaged;

    final masterKey = _unlockMasterKey(header['slots'], password);
    final decrypted = AppImportService.gcmDecrypt(
      masterKey,
      AppImportService.hexDecode(params['nonce']),
      _join(
        AppImportService.base64Decode(db),
        AppImportService.hexDecode(params['tag']),
      ),
    );
    // The master key was right, so a failure here means a damaged file.
    if (decrypted == null) throw _damaged;

    final content = AppImportService.decodeJson(decrypted);
    if (content is! Map) throw _damaged;
    return _readDb(content);
  }

  static const AppImportException _damaged = AppImportException(
    AppImportErrorCode.damaged,
  );

  static Uint8List _unlockMasterKey(Object? slots, String password) {
    if (slots is! List) throw _damaged;
    final passwordSlots = [
      for (final slot in slots)
        if (slot is Map && slot['type'] == _passwordSlotType) slot,
    ];
    if (passwordSlots.isEmpty) {
      throw const AppImportException(AppImportErrorCode.noPasswordSlot);
    }
    if (passwordSlots.length > AppConstants.aegisMaxPasswordSlots) {
      throw _damaged;
    }

    final passwordBytes = Uint8List.fromList(utf8.encode(password));
    for (final slot in passwordSlots) {
      final keyParams = slot['key_params'];
      if (keyParams is! Map) throw _damaged;
      final derived = _scrypt(slot, passwordBytes);
      final masterKey = AppImportService.gcmDecrypt(
        derived,
        AppImportService.hexDecode(keyParams['nonce']),
        _join(
          AppImportService.hexDecode(slot['key']),
          AppImportService.hexDecode(keyParams['tag']),
        ),
      );
      if (masterKey != null) {
        if (masterKey.length != AppConstants.aesKeySize) throw _damaged;
        return masterKey;
      }
    }
    throw const AppImportException(AppImportErrorCode.wrongPassword);
  }

  /// scrypt with the cost values read from the file. They are checked first,
  /// so a crafted file cannot ask for huge memory or time.
  static Uint8List _scrypt(Map slot, Uint8List passwordBytes) {
    final n = slot['n'];
    final r = slot['r'];
    final p = slot['p'];
    if (n is! int || r is! int || p is! int) throw _damaged;
    final isPowerOfTwo = n > 1 && (n & (n - 1)) == 0;
    if (!isPowerOfTwo ||
        r < 1 ||
        p < 1 ||
        p > AppConstants.aegisMaxScryptP ||
        n > AppConstants.aegisMaxScryptNTimesR ~/ r) {
      throw _damaged;
    }
    final salt = AppImportService.hexDecode(slot['salt']);
    AppImportService.checkSalt(salt);

    final scrypt = Scrypt()
      ..init(ScryptParameters(n, r, p, _scryptKeyLength, salt));
    return scrypt.process(passwordBytes);
  }

  static List<ImportEntry> _readDb(Map db) {
    final entries = db['entries'];
    if (entries is! List) throw _damaged;
    AppImportService.checkAccountCount(entries.length);
    return [for (final entry in entries) _readEntry(entry)];
  }

  static ImportEntry _readEntry(Object? entry) {
    if (entry is! Map) return const ImportEntry.problem(ImportProblem.damaged);

    var wrongShape = false;
    void bad() => wrongShape = true;

    final rawInfo = entry['info'];
    if (rawInfo is! Map) bad();
    final info = rawInfo is Map ? rawInfo : const {};

    return ImportEntryBuilder.build(
      name: AppImportService.text(entry, 'name', bad),
      issuer: AppImportService.text(entry, 'issuer', bad),
      note: AppImportService.text(entry, 'note', bad),
      type: AppImportService.text(entry, 'type', bad),
      secret: AppImportService.text(info, 'secret', bad),
      algorithm: AppImportService.text(info, 'algo', bad),
      digits: AppImportService.integer(info, 'digits', bad),
      period: AppImportService.integer(info, 'period', bad),
      counter: AppImportService.integer(info, 'counter', bad),
      wrongShape: wrongShape,
    );
  }

  static Uint8List _join(Uint8List a, Uint8List b) =>
      Uint8List(a.length + b.length)
        ..setAll(0, a)
        ..setAll(a.length, b);
}
