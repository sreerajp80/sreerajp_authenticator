// File Path: sreerajp_authenticator/lib/models/import_entry.dart
// Author: Sreeraj P
// Description: One account read from another app's export (Google
// Authenticator, Aegis or 2FAS), or the reason it cannot be imported.

import 'package:sreerajp_authenticator/models/account.dart';

/// Why one account in an export cannot be imported.
enum ImportProblem {
  damaged,
  missingSecret,
  shortSecret,
  unsupportedAlgorithm,
  unsupportedDigits,
  unsupportedType,
}

/// One account in an export. Exactly one of [account] and [problem] is set.
class ImportEntry {
  final String name;
  final String? issuer;
  final Account? account;
  final ImportProblem? problem;

  const ImportEntry.ok(Account this.account)
    : name = '',
      issuer = null,
      problem = null;

  const ImportEntry.problem(
    ImportProblem this.problem, {
    this.name = '',
    this.issuer,
  }) : account = null;

  String get displayName => account?.name ?? name;

  String? get displayIssuer => account?.issuer ?? issuer;
}
