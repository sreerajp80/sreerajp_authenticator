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

  group('plain file', () {
    test('is recognised as 2FAS without a password', () {
      final file = AppImportService.parseBytes(
        bytesOf(twoFasPlain([twoFasService()])),
      );
      expect(file.format, AppImportFormat.twoFas);
      expect(file.needsPassword, isFalse);
    });

    test('reads TOTP, HOTP and Steam accounts', () {
      final entries = read(
        twoFasPlain([
          twoFasService(algorithm: 'SHA512', digits: 8, period: 60),
          twoFasService(tokenType: 'HOTP', counter: 3),
          twoFasService(name: 'Steam', account: 'gamer', tokenType: 'STEAM'),
        ]),
      );

      final totp = entries[0].account!;
      expect(totp.name, 'user@example.com');
      expect(totp.issuer, 'GitHub');
      expect(totp.algorithm, 'SHA512');
      expect(totp.digits, 8);
      expect(totp.period, 60);

      final hotp = entries[1].account!;
      expect(hotp.type, 'hotp');
      expect(hotp.counter, 3);

      final steam = entries[2].account!;
      expect(steam.algorithm, 'STEAM');
      expect(steam.digits, 5);
      expect(steam.name, 'gamer');
    });

    test('names: otp.issuer wins; the service name fills gaps', () {
      final entries = read(
        twoFasPlain([
          twoFasService(issuer: 'GitHub Inc'),
          twoFasService(account: ''),
          twoFasService(account: null),
        ]),
      );
      expect(entries[0].account!.issuer, 'GitHub Inc');
      expect(entries[1].account!.name, 'GitHub');
      expect(entries[2].account!.name, 'GitHub');
    });

    test('marks unsupported and broken accounts, keeps the rest', () {
      final entries = read(
        twoFasPlain([
          twoFasService(algorithm: 'SHA224'),
          twoFasService(tokenType: 'MOTP'),
          twoFasService(secret: null),
          twoFasService(secret: true),
          twoFasService(name: null, account: null),
          twoFasService(),
        ]),
      );
      expect(entries.map((e) => e.problem), [
        ImportProblem.unsupportedAlgorithm,
        ImportProblem.unsupportedType,
        ImportProblem.missingSecret,
        ImportProblem.damaged,
        ImportProblem.damaged,
        null,
      ]);
    });

    test('an empty file has no accounts', () {
      expect(
        () => read(twoFasPlain([])),
        failsWith(AppImportErrorCode.noAccounts),
      );
    });
  });

  group('encrypted file', () {
    test('needs a password and opens with the right one', () {
      final json = twoFasEncrypted([twoFasService()], 'secret pass');
      final file = AppImportService.parseBytes(bytesOf(json));
      expect(file.needsPassword, isTrue);
      final entries = AppImportService.readEntriesSync(
        file,
        password: 'secret pass',
      );
      expect(entries.single.account!.secret, rfcSecretBase32);
    });

    test('a wrong password is reported as such', () {
      expect(
        () => read(twoFasEncrypted([twoFasService()], 'a'), password: 'b'),
        failsWith(AppImportErrorCode.wrongPassword),
      );
    });

    test('a broken servicesEncrypted value is damaged', () {
      for (final value in ['abc', 'a:b', '!!:!!:!!', 'AAAA:AAAA:AAAA']) {
        final json = twoFasEncrypted([twoFasService()], 'a')
          ..['servicesEncrypted'] = value;
        expect(
          () => read(json, password: 'a'),
          failsWith(AppImportErrorCode.damaged),
          reason: value,
        );
      }
    });
  });
}
