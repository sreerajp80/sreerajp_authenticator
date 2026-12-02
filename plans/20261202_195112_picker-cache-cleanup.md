# Delete the file picker's cached copies after every import

**Status:** completed

## What the issue is

On Android, `file_picker` copies each file the user picks into the app's cache folder
(`cache/file_picker/<random id>/<file name>`), and the app reads that copy. The copy stays there
until `FilePicker.clearTemporaryFiles()` is called, or until Android clears the cache when it is
short of space.

The "Scan from image" import (`QrImageService`) already deletes the copy after every pick
(`change_log/20261202_075421_import-qr-from-image.md`). Two other imports do not:

| Import | Where | What the leftover copy holds | Risk |
|--------|-------|-------------------------------|------|
| Aegis / 2FAS | `AppImportService.pickAndRead` | The export file. **A plain (no password) export holds every secret key as readable text** | High |
| Backup restore | `ExportImportService.importAccountsEncrypted` | The `.aes` backup: encrypted with the user's password | Low, but still a copy of the vault that nobody asked to keep |

The app's own folders are private, and `android:allowBackup="false"` keeps them out of cloud
backup. But a secret should not stay on disk after it is no longer needed (hard rule 5:
plaintext exists only for a short time), and a rooted phone or a forensic copy of the device
could read it. This is listed as an open risk in `docs/security.md` §17.

A second gap: if the app is closed or killed in the middle of an import (after the pick, before
the cleanup), the copy stays until something clears it.

## Plan for the fix

1. **One shared helper**, so all three imports clean up the same way:
   new `lib/services/file_picker_cleanup.dart` with
   `FilePickerCleanup.clearCopies()`. It calls `FilePicker.clearTemporaryFiles()`, catches and
   logs any error (error type only), and never throws. `QrImageService` moves to this helper;
   its private `_clearPickerCopies` is removed.
2. **Aegis / 2FAS:** in `AppImportService.pickAndRead`, wrap the pick and the read in
   `try { … } finally { await FilePickerCleanup.clearCopies(); }`. The file is fully read into
   memory by `readFile` before the `finally` runs, so the later password step and review still
   work.
3. **Backup restore:** the same `try … finally` in
   `ExportImportService.importAccountsEncrypted`.
4. **Startup sweep:** call `FilePickerCleanup.clearCopies()` once when the app starts, without
   waiting for it (`unawaited`), so a copy left by a killed import is removed on the next start.
   This is one line in `lib/main.dart`, after the existing start-up calls; it does not slow the
   start.

Not changed: backup **export**. It hands the bytes to the system save screen (`saveFile`), which
writes straight to the place the user chose; the app keeps no copy of its own.

## Files to be changed

| File | Change |
|------|--------|
| `lib/services/file_picker_cleanup.dart` | **New.** `FilePickerCleanup.clearCopies()` |
| `lib/services/qr_image_service.dart` | Use the shared helper; remove `_clearPickerCopies` |
| `lib/services/app_import_service.dart` | `pickAndRead`: cleanup in `finally` |
| `lib/services/export_import_service.dart` | `importAccountsEncrypted`: cleanup in `finally` |
| `lib/main.dart` | One `unawaited(FilePickerCleanup.clearCopies())` at start-up |
| `test/services/file_picker_cleanup_test.dart` | **New.** A fake `FilePickerPlatform` (subclass, so no new test dependency) checks that each of the three `pickAndRead` / `importAccountsEncrypted` paths calls the cleanup: after success, after a read error, after a cancelled pick; and that `clearCopies()` never throws when the platform call fails |
| `docs/security.md` | §17: remove the open risk; note the cleanup and the start-up sweep (§3.1 / storage section) |
| `docs/architecture.md` | List the new service, if services are listed there |

No user-visible text changes, so no ARB changes.

## Security impact

Storage only: removes leftover plain copies of imported secret files from the app cache. No new
permission, dependency, network use or input path. If the cleanup call fails, the import still
works and the error type is logged (no path, no content).

## Testing

- `dart format .`, `flutter analyze` (zero issues), `flutter test`.
- Manual on a phone (dev flavor): import a plain Aegis or 2FAS export, then check the app's
  `cache/file_picker/` folder is empty (for example with Android Studio's Device Explorer). Do the
  same for a backup restore.
