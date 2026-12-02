// File Path: sreerajp_authenticator/lib/services/file_picker_cleanup.dart
// Author: Sreeraj P
// Description: Deletes the copies the file picker keeps in the app's cache.
//   On Android, every picked file is copied into cache/file_picker/ and the
//   app reads that copy. An imported export can hold secret keys in plain
//   text, so the copies are removed after every import and once at start-up.

import 'package:file_picker/file_picker.dart';
import 'package:sreerajp_authenticator/utils/app_logger.dart';

class FilePickerCleanup {
  FilePickerCleanup._();

  /// Deletes every file the picker has copied into the app's cache.
  /// Never throws: a failed cleanup must not break the import. Only the
  /// error type is logged, never a path.
  static Future<void> clearCopies() async {
    try {
      await FilePicker.clearTemporaryFiles();
    } catch (e) {
      AppLogger.error('Failed to clear the file picker copies', e);
    }
  }
}
