import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/core.dart'
    show BarcodeFormat, BarcodeWriter, ImageDecodeException;
import 'package:sreerajp_authenticator/services/qr_image_service.dart';
import 'package:sreerajp_authenticator/utils/constants.dart';

void main() {
  Matcher failsWith(QrImageErrorCode code) =>
      throwsA(isA<QrImageException>().having((e) => e.code, 'code', code));

  final someBytes = Uint8List.fromList([1, 2, 3]);

  group('readBytes with a fake decoder', () {
    test('returns every QR text, each one once, in order', () async {
      final texts = await QrImageService.readBytes(
        someBytes,
        decoder: (_) async => ['b', 'a', '', 'b', 'c'],
      );
      expect(texts, ['b', 'a', 'c']);
    });

    test('an image with no QR code is refused', () {
      expect(
        QrImageService.readBytes(someBytes, decoder: (_) async => []),
        failsWith(QrImageErrorCode.noQrCode),
      );
      expect(
        QrImageService.readBytes(someBytes, decoder: (_) async => ['']),
        failsWith(QrImageErrorCode.noQrCode),
      );
    });

    test('a file that is not an image is refused', () {
      expect(
        QrImageService.readBytes(
          someBytes,
          decoder: (_) async => throw const ImageDecodeException('bad'),
        ),
        failsWith(QrImageErrorCode.unreadable),
      );
    });

    test('any other decoder error becomes "unreadable"', () {
      expect(
        QrImageService.readBytes(
          someBytes,
          decoder: (_) async => throw StateError('engine stopped'),
        ),
        failsWith(QrImageErrorCode.unreadable),
      );
    });

    test('the exception text holds only the code', () {
      expect(
        const QrImageException(QrImageErrorCode.tooLarge).toString(),
        'QrImageException(tooLarge)',
      );
    });
  });

  group('readFile', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('qr_image_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('a file over the size limit is refused before it is read', () async {
      final file = File('${dir.path}/big.png');
      final raf = file.openSync(mode: FileMode.write);
      raf.truncateSync(AppConstants.qrImageMaxFileBytes + 1);
      raf.closeSync();
      var decoded = false;
      await expectLater(
        QrImageService.readFile(
          file,
          decoder: (_) async {
            decoded = true;
            return ['x'];
          },
        ),
        failsWith(QrImageErrorCode.tooLarge),
      );
      expect(decoded, isFalse);
    });

    test('a missing file is "unreadable"', () {
      expect(
        QrImageService.readFile(File('${dir.path}/missing.png')),
        failsWith(QrImageErrorCode.unreadable),
      );
    });

    test('a file within the limit is passed to the decoder', () async {
      final file = File('${dir.path}/small.png')..writeAsBytesSync([9, 8, 7]);
      final texts = await QrImageService.readFile(
        file,
        decoder: (bytes) async {
          expect(bytes, [9, 8, 7]);
          return ['otpauth://totp/x?secret=JBSWY3DPEHPK3PXP'];
        },
      );
      expect(texts, ['otpauth://totp/x?secret=JBSWY3DPEHPK3PXP']);
    });
  });

  group('real QR engine', () {
    Future<Uint8List> qrPng(String text) async {
      final symbol = await const BarcodeWriter(BarcodeFormat.qrCode)
          .encode(text);
      return symbol.toPng(moduleSize: 8);
    }

    testWidgets('reads a Google export link from a PNG', (tester) async {
      const link = 'otpauth-migration://offline?data=CjEKCkhlbGxvId6tvu8SGA';
      final texts = await tester.runAsync(() async {
        return QrImageService.readBytes(await qrPng(link));
      });
      expect(texts, [link]);
    });

    testWidgets('bytes that are not an image are "unreadable"', (tester) async {
      Object? error;
      await tester.runAsync(() async {
        try {
          await QrImageService.readBytes(Uint8List.fromList([1, 2, 3, 4]));
        } catch (e) {
          error = e;
        }
      });
      expect(
        error,
        isA<QrImageException>().having(
          (e) => e.code,
          'code',
          QrImageErrorCode.unreadable,
        ),
      );
    });
  });
}
