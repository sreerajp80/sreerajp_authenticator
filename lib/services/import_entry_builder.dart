// File Path: sreerajp_authenticator/lib/services/import_entry_builder.dart
// Author: Sreeraj P
// Description: Checks one account read from an Aegis or 2FAS export and turns
// it into an ImportEntry. All input is untrusted.

import 'package:sreerajp_authenticator/models/account.dart';
import 'package:sreerajp_authenticator/models/import_entry.dart';
import 'package:sreerajp_authenticator/utils/constants.dart';

/// Builds [ImportEntry] values from the plain fields that the Aegis and 2FAS
/// formats share. Never throws: bad data becomes an entry with a problem.
class ImportEntryBuilder {
  ImportEntryBuilder._();

  static final RegExp _base32 = RegExp(r'^[A-Z2-7]+$');

  static const Set<String> _algorithms = {'SHA1', 'SHA256', 'SHA512'};

  /// Builds one entry.
  ///
  /// [type] is `totp`, `hotp` or `steam` (any case). [secret] is Base32.
  /// Null values mean the field was missing. Any value of the wrong JSON type
  /// must be passed as [wrongShape] = true by the caller.
  static ImportEntry build({
    required String? name,
    required String? issuer,
    required String? secret,
    required String? type,
    String? algorithm,
    int? digits,
    int? period,
    int? counter,
    String? note,
    bool wrongShape = false,
  }) {
    final cleanName = (name ?? '').trim();
    final cleanIssuer = (issuer ?? '').trim();
    final shownName = cleanName.isEmpty ? cleanIssuer : cleanName;
    final shownIssuer = cleanIssuer.isEmpty ? null : cleanIssuer;

    ImportEntry problem(ImportProblem value) => ImportEntry.problem(
      value,
      name: _clip(shownName),
      issuer: shownIssuer == null ? null : _clip(shownIssuer),
    );

    final cleanNote = (note ?? '').trim();
    if (wrongShape ||
        shownName.isEmpty ||
        shownName.length > AppConstants.appImportMaxTextLength ||
        cleanIssuer.length > AppConstants.appImportMaxTextLength ||
        cleanNote.length > AppConstants.syncMaxFieldLength) {
      return problem(ImportProblem.damaged);
    }

    final typeName = (type ?? '').trim().toLowerCase();
    if (typeName != 'totp' && typeName != 'hotp' && typeName != 'steam') {
      return problem(ImportProblem.unsupportedType);
    }

    final cleanSecret = (secret ?? '')
        .toUpperCase()
        .replaceAll(' ', '')
        .replaceAll('-', '')
        .replaceAll('=', '');
    if (cleanSecret.isEmpty) return problem(ImportProblem.missingSecret);
    if (cleanSecret.length > AppConstants.appImportMaxSecretLength ||
        !_base32.hasMatch(cleanSecret)) {
      return problem(ImportProblem.damaged);
    }

    if (typeName == 'steam') {
      // Steam codes always use 5 characters and 30 seconds. The app marks
      // them by the algorithm name, as its own QR import does.
      return ImportEntry.ok(
        Account(
          name: shownName,
          secret: cleanSecret,
          issuer: shownIssuer,
          description: cleanNote.isEmpty ? null : cleanNote,
          type: 'totp',
          digits: 5,
          period: 30,
          algorithm: 'STEAM',
        ),
      );
    }

    final algorithmName = (algorithm ?? 'SHA1').trim().toUpperCase();
    if (!_algorithms.contains(algorithmName)) {
      return problem(ImportProblem.unsupportedAlgorithm);
    }

    final digitCount = digits ?? 6;
    if (digitCount < 6 || digitCount > 8) {
      return problem(ImportProblem.unsupportedDigits);
    }

    final seconds = period ?? 30;
    if (typeName == 'totp' &&
        (seconds < AppConstants.appImportMinPeriod ||
            seconds > AppConstants.appImportMaxPeriod)) {
      return problem(ImportProblem.damaged);
    }

    final hotpCounter = counter ?? 0;
    if (typeName == 'hotp' && hotpCounter < 0) {
      return problem(ImportProblem.damaged);
    }

    if (cleanSecret.length < AppConstants.minSecretLength) {
      return problem(ImportProblem.shortSecret);
    }

    return ImportEntry.ok(
      Account(
        name: shownName,
        secret: cleanSecret,
        issuer: shownIssuer,
        description: cleanNote.isEmpty ? null : cleanNote,
        type: typeName,
        counter: typeName == 'hotp' ? hotpCounter : null,
        digits: digitCount,
        period: typeName == 'totp' ? seconds : 30,
        algorithm: algorithmName,
      ),
    );
  }

  /// Keeps a name shown on a problem row short, even in a damaged entry.
  static String _clip(String value) =>
      value.length <= AppConstants.appImportMaxTextLength
      ? value
      : value.substring(0, AppConstants.appImportMaxTextLength);
}
