import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sreerajp_authenticator/services/app_import_service.dart';
import 'package:sreerajp_authenticator/utils/constants.dart';

import 'app_import_test_data.dart';

void main() {
  Matcher failsWith(AppImportErrorCode code) =>
      throwsA(isA<AppImportException>().having((e) => e.code, 'code', code));

  group('format detection', () {
    test('files that are not Aegis or 2FAS are refused', () {
      for (final bytes in <List<int>>[
        utf8.encode('not json'),
        utf8.encode('[1, 2, 3]'),
        utf8.encode('{"accounts": []}'),
        utf8.encode('v3:abc:def:ghi'),
        [0xff, 0xd8, 0xff, 0xe0, 0x00],
        <int>[],
      ]) {
        expect(
          () => AppImportService.parseBytes(Uint8List.fromList(bytes)),
          failsWith(AppImportErrorCode.unknownFormat),
        );
      }
    });

    test('a UTF-8 byte order mark is allowed', () {
      final bytes = Uint8List.fromList([
        0xef,
        0xbb,
        0xbf,
        ...bytesOf(aegisPlain([aegisEntry()])),
      ]);
      expect(AppImportService.parseBytes(bytes).format, AppImportFormat.aegis);
    });
  });

  group('limits', () {
    test('too many accounts', () {
      final many = List.filled(
        AppConstants.appImportMaxAccounts + 1,
        twoFasService(),
      );
      final file = AppImportService.parseBytes(bytesOf(twoFasPlain(many)));
      expect(
        () => AppImportService.readEntriesSync(file),
        failsWith(AppImportErrorCode.tooLarge),
      );
    });

    test('a file above the size limit is not read', () async {
      final dir = await Directory.systemTemp.createTemp('app_import_test');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/big.json');
      final sink = file.openWrite();
      sink.add(Uint8List(AppConstants.appImportMaxFileBytes + 1));
      await sink.close();
      await expectLater(
        AppImportService.readFile(file),
        failsWith(AppImportErrorCode.tooLarge),
      );
    });

    test('readFile reads and recognises a real file', () async {
      final dir = await Directory.systemTemp.createTemp('app_import_test');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/export.2fas');
      await file.writeAsBytes(bytesOf(twoFasPlain([twoFasService()])));
      final read = await AppImportService.readFile(file);
      expect(read.format, AppImportFormat.twoFas);
    });
  });

  test('errors hold only a code', () {
    expect(
      const AppImportException(AppImportErrorCode.damaged).toString(),
      'AppImportException(damaged)',
    );
  });
}
