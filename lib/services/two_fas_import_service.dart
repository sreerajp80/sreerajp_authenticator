// File Path: sreerajp_authenticator/lib/services/two_fas_import_service.dart
// Author: Sreeraj P
// Description: Reads a 2FAS export (.2fas file, plain or password-protected).
// Format: BackupContent, DataEncrypted and BackupKeyGeneratorPbkdf in the
// 2fas-android repository. All input is untrusted.

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:sreerajp_authenticator/models/import_entry.dart';
import 'package:sreerajp_authenticator/services/app_import_service.dart';
import 'package:sreerajp_authenticator/services/import_entry_builder.dart';
import 'package:sreerajp_authenticator/utils/constants.dart';

/// 2FAS layout: `{services, groups, schemaVersion, ..., servicesEncrypted?,
/// reference?}`. In an encrypted file `services` is empty and
/// `servicesEncrypted` is `base64(ciphertext+tag):base64(salt):base64(iv)`.
/// The key is PBKDF2-HMAC-SHA256 (10,000 rounds, 32 bytes) of the password;
/// the cipher is AES-256-GCM. The plaintext is the JSON list of services.
class TwoFasImportService {
  TwoFasImportService._();

  static bool looksLikeTwoFas(Map<String, dynamic> json) =>
      json.containsKey('schemaVersion') && json['services'] is List;

  static bool isEncrypted(Map<String, dynamic> json) {
    final encrypted = json['servicesEncrypted'];
    return encrypted is String && encrypted.trim().isNotEmpty;
  }

  static const AppImportException _damaged = AppImportException(
    AppImportErrorCode.damaged,
  );

  /// Throws only [AppImportException] for a whole-file problem. A bad account
  /// becomes an [ImportEntry] with a problem.
  static List<ImportEntry> readEntries(
    Map<String, dynamic> json, {
    String? password,
  }) {
    final Object? services;
    if (isEncrypted(json)) {
      if (password == null || password.isEmpty) {
        throw const AppImportException(AppImportErrorCode.wrongPassword);
      }
      services = _decryptServices(
        json['servicesEncrypted'] as String,
        password,
      );
    } else {
      services = json['services'];
    }
    if (services is! List) throw _damaged;
    AppImportService.checkAccountCount(services.length);
    return [for (final service in services) _readService(service)];
  }

  static Object? _decryptServices(String value, String password) {
    final parts = value.trim().split(':');
    if (parts.length != 3) throw _damaged;
    final cipherAndTag = AppImportService.base64Decode(parts[0]);
    final salt = AppImportService.base64Decode(parts[1]);
    final iv = AppImportService.base64Decode(parts[2]);
    AppImportService.checkSalt(salt);
    if (iv.length < 8 || iv.length > 32) throw _damaged;

    final pbkdf2 = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(
        Pbkdf2Parameters(
          salt,
          AppConstants.twoFasPbkdf2Iterations,
          AppConstants.aesKeySize,
        ),
      );
    final key = pbkdf2.process(Uint8List.fromList(utf8.encode(password)));

    final plain = AppImportService.gcmDecrypt(key, iv, cipherAndTag);
    if (plain == null) {
      throw const AppImportException(AppImportErrorCode.wrongPassword);
    }
    return AppImportService.decodeJson(plain);
  }

  static ImportEntry _readService(Object? service) {
    if (service is! Map) {
      return const ImportEntry.problem(ImportProblem.damaged);
    }

    var wrongShape = false;
    void bad() => wrongShape = true;

    final rawOtp = service['otp'];
    if (rawOtp != null && rawOtp is! Map) bad();
    final otp = rawOtp is Map ? rawOtp : const {};

    // The service name is the site (for example "GitHub"); otp.account is
    // the user name. Either may be missing.
    final serviceName = AppImportService.text(service, 'name', bad);
    final account = AppImportService.text(otp, 'account', bad);
    final issuer = AppImportService.text(otp, 'issuer', bad);

    return ImportEntryBuilder.build(
      name: _firstFilled(account, serviceName),
      issuer: _firstFilled(issuer, serviceName),
      secret: AppImportService.text(service, 'secret', bad),
      type: AppImportService.text(otp, 'tokenType', bad) ?? 'TOTP',
      algorithm: AppImportService.text(otp, 'algorithm', bad),
      digits: AppImportService.integer(otp, 'digits', bad),
      period: AppImportService.integer(otp, 'period', bad),
      counter: AppImportService.integer(otp, 'counter', bad),
      wrongShape: wrongShape,
    );
  }

  static String? _firstFilled(String? first, String? second) =>
      (first != null && first.trim().isNotEmpty) ? first : second;
}
