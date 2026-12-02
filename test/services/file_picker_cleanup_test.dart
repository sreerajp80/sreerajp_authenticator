import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sreerajp_authenticator/services/app_import_service.dart';
import 'package:sreerajp_authenticator/services/export_import_service.dart';
import 'package:sreerajp_authenticator/services/file_picker_cleanup.dart';
import 'package:sreerajp_authenticator/services/qr_image_service.dart';

/// A picked file on disk.
final class _FakeFile extends PlatformFile {
  final File file;

  _FakeFile(this.file);

  @override
  String get name => file.uri.pathSegments.last;

  @override
  Uri get uri => file.uri;

  @override
  get xFile => throw UnimplementedError();

  @override
  Future<int?> length() async => file.length();

  @override
  int? lengthSync() => file.lengthSync();

  @override
  Future<Uint8List> readAsBytes() => file.readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() =>
      file.openRead().map(Uint8List.fromList);
}

/// Returns [picked] from every pick and counts the cleanup calls.
class _FakePicker extends FilePickerPlatform {
  PlatformFile? picked;
  bool clearFails = false;
  int clearCalls = 0;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => picked;

  @override
  Future<void> clearTemporaryFiles() async {
    clearCalls++;
    if (clearFails) throw Exception('cache folder busy');
  }
}

void main() {
  late FilePickerPlatform original;
  late _FakePicker picker;
  late Directory dir;

  setUp(() {
    original = FilePickerPlatform.instance;
    picker = _FakePicker();
    FilePickerPlatform.instance = picker;
    dir = Directory.systemTemp.createTempSync('picker_cleanup_test');
  });

  tearDown(() {
    FilePickerPlatform.instance = original;
    dir.deleteSync(recursive: true);
  });

  /// Makes the picker return a file holding [bytes].
  void pick(List<int> bytes) {
    final file = File('${dir.path}/picked')..writeAsBytesSync(bytes);
    picker.picked = _FakeFile(file);
  }

  group('clearCopies', () {
    test('asks the picker to delete its copies', () async {
      await FilePickerCleanup.clearCopies();
      expect(picker.clearCalls, 1);
    });

    test('never throws when the cleanup fails', () async {
      picker.clearFails = true;
      await FilePickerCleanup.clearCopies();
      expect(picker.clearCalls, 1);
    });
  });

  group('Aegis / 2FAS import', () {
    test('cleans up after a file is read', () async {
      pick('{"services": [], "schemaVersion": 4}'.codeUnits);
      await AppImportService.pickAndRead();
      expect(picker.clearCalls, 1);
    });

    test('cleans up after a file that cannot be read', () async {
      pick('not an export'.codeUnits);
      await expectLater(
        AppImportService.pickAndRead(),
        throwsA(isA<AppImportException>()),
      );
      expect(picker.clearCalls, 1);
    });

    test('cleans up after a cancelled pick', () async {
      expect(await AppImportService.pickAndRead(), isNull);
      expect(picker.clearCalls, 1);
    });

    test('a failed cleanup does not hide the result', () async {
      picker.clearFails = true;
      pick('{"services": [], "schemaVersion": 4}'.codeUnits);
      expect(await AppImportService.pickAndRead(), isNotNull);
    });
  });

  group('backup restore', () {
    test('cleans up after a file that cannot be read', () async {
      pick('not a backup'.codeUnits);
      await expectLater(
        ExportImportService().importAccountsEncrypted('password'),
        throwsA(isA<BackupPasswordException>()),
      );
      expect(picker.clearCalls, 1);
    });

    test('cleans up after a cancelled pick', () async {
      expect(
        await ExportImportService().importAccountsEncrypted('password'),
        isNull,
      );
      expect(picker.clearCalls, 1);
    });
  });

  group('QR image import', () {
    test('cleans up after an image that cannot be read', () async {
      pick([1, 2, 3]);
      await expectLater(
        QrImageService.pickAndRead(),
        throwsA(isA<QrImageException>()),
      );
      expect(picker.clearCalls, 1);
    });

    test('cleans up after a cancelled pick', () async {
      expect(await QrImageService.pickAndRead(), isNull);
      expect(picker.clearCalls, 1);
    });
  });
}
