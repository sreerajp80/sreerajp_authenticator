import 'package:flutter_test/flutter_test.dart';
import 'package:sreerajp_authenticator/models/import_entry.dart';
import 'package:sreerajp_authenticator/services/app_import_service.dart';

import 'app_import_test_data.dart';

void main() {
  List<ImportEntry> read(Map<String, dynamic> json, {String? password}) =>
      AppImportService.readEntriesSync(
        AppImportService.parseBytes(bytesOf(json)),
        password: password,
      );

  Matcher failsWith(AppImportErrorCode code) =>
      throwsA(isA<AppImportException>().having((e) => e.code, 'code', code));

  group('plain vault', () {
    test('is recognised as Aegis without a password', () {
      final file = AppImportService.parseBytes(
        bytesOf(aegisPlain([aegisEntry()])),
      );
      expect(file.format, AppImportFormat.aegis);
      expect(file.needsPassword, isFalse);
    });

    test('reads TOTP, HOTP and Steam accounts', () {
      final entries = read(
        aegisPlain([
          aegisEntry(note: 'work', algo: 'SHA256', digits: 8, period: 60),
          aegisEntry(type: 'hotp', name: 'counter', counter: 7),
          aegisEntry(type: 'steam', name: 'gamer', issuer: 'Steam', digits: 5),
        ]),
      );

      final totp = entries[0].account!;
      expect(totp.name, 'user@example.com');
      expect(totp.issuer, 'Example');
      expect(totp.description, 'work');
      expect(totp.secret, rfcSecretBase32);
      expect(totp.type, 'totp');
      expect(totp.algorithm, 'SHA256');
      expect(totp.digits, 8);
      expect(totp.period, 60);

      final hotp = entries[1].account!;
      expect(hotp.type, 'hotp');
      expect(hotp.counter, 7);

      final steam = entries[2].account!;
      expect(steam.type, 'totp');
      expect(steam.algorithm, 'STEAM');
      expect(steam.digits, 5);
    });

    test('marks unsupported and broken accounts, keeps the rest', () {
      final entries = read(
        aegisPlain([
          aegisEntry(type: 'motp'),
          aegisEntry(type: 'yandex'),
          aegisEntry(algo: 'MD5'),
          aegisEntry(digits: 4),
          aegisEntry(secret: ''),
          aegisEntry(secret: 'GEZDGNBV'),
          aegisEntry(secret: 'not base32!'),
          aegisEntry(secret: 12345),
          'not an object',
          aegisEntry(),
        ]),
      );
      expect(entries.map((e) => e.problem), [
        ImportProblem.unsupportedType,
        ImportProblem.unsupportedType,
        ImportProblem.unsupportedAlgorithm,
        ImportProblem.unsupportedDigits,
        ImportProblem.missingSecret,
        ImportProblem.shortSecret,
        ImportProblem.damaged,
        ImportProblem.damaged,
        ImportProblem.damaged,
        null,
      ]);
      // A problem row still shows the account's name.
      expect(entries[0].displayName, 'user@example.com');
    });

    test('an empty vault has no accounts', () {
      expect(
        () => read(aegisPlain([])),
        failsWith(AppImportErrorCode.noAccounts),
      );
    });

    test('entries that are not a list mean a damaged file', () {
      final json = aegisPlain([]);
      (json['db'] as Map)['entries'] = 'oops';
      expect(() => read(json), failsWith(AppImportErrorCode.damaged));
    });
  });

  group('encrypted vault', () {
    test('needs a password', () {
      final file = AppImportService.parseBytes(
        bytesOf(aegisEncrypted([aegisEntry()], 'pass word ✓')),
      );
      expect(file.needsPassword, isTrue);
      expect(
        () => AppImportService.readEntriesSync(file),
        failsWith(AppImportErrorCode.wrongPassword),
      );
    });

    test('opens with the right password (UTF-8)', () {
      final entries = read(
        aegisEncrypted([aegisEntry()], 'pass word ✓'),
        password: 'pass word ✓',
      );
      expect(entries.single.account!.secret, rfcSecretBase32);
    });

    test('a wrong password is reported as such', () {
      expect(
        () => read(aegisEncrypted([aegisEntry()], 'right'), password: 'wrong'),
        failsWith(AppImportErrorCode.wrongPassword),
      );
    });

    test('tries every password slot', () {
      final json = aegisEncrypted([aegisEntry()], 'right', slotCount: 2);
      // Break the first slot; the second one still opens the vault.
      final slots = (json['header'] as Map)['slots'] as List;
      final first = slots[0] as Map;
      first['key'] = '00' * 32;
      expect(read(json, password: 'right').single.account, isNotNull);
    });

    test('a fingerprint-only vault cannot be opened', () {
      expect(
        () => read(
          aegisEncrypted([aegisEntry()], 'x', slotType: 2),
          password: 'x',
        ),
        failsWith(AppImportErrorCode.noPasswordSlot),
      );
    });

    test('scrypt values outside the limits are refused before use', () {
      for (final change in <Map<String, Object>>[
        {'n': 1 << 22},
        {'n': 1000},
        {'r': 2048},
        {'p': 16},
        {'n': 'big'},
      ]) {
        final json = aegisEncrypted([aegisEntry()], 'x');
        final slot = ((json['header'] as Map)['slots'] as List)[0] as Map;
        slot.addAll(change);
        expect(
          () => read(json, password: 'x'),
          failsWith(AppImportErrorCode.damaged),
          reason: '$change',
        );
      }
    });

    test('a changed vault body is damaged, not a wrong password', () {
      final json = aegisEncrypted([aegisEntry()], 'x');
      final params = (json['header'] as Map)['params'] as Map;
      params['tag'] = '00' * 16;
      expect(
        () => read(json, password: 'x'),
        failsWith(AppImportErrorCode.damaged),
      );
    });

    test('Aegis default cost (N = 2^15) works', () {
      final entries = read(
        aegisEncrypted([aegisEntry()], 'x', n: 1 << 15),
        password: 'x',
      );
      expect(entries.single.account, isNotNull);
    });

    test('reads in a background isolate', () async {
      final file = AppImportService.parseBytes(
        bytesOf(aegisEncrypted([aegisEntry()], 'x')),
      );
      final entries = await AppImportService.readEntries(file, password: 'x');
      expect(entries.single.account!.secret, rfcSecretBase32);
      await expectLater(
        AppImportService.readEntries(file, password: 'y'),
        failsWith(AppImportErrorCode.wrongPassword),
      );
    });
  });
}
