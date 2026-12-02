# Change log: Delete the file picker's cached copies after every import

Implements plan: `plans/20261202_195112_picker-cache-cleanup.md`

## Why

On Android, `file_picker` copies each picked file into the app's `cache/file_picker/` folder.
The backup restore and the Aegis / 2FAS import never deleted that copy. A plain Aegis or 2FAS
export holds every secret key as readable text, so a copy could stay on disk after the import.

## What changed

| File | Change |
|------|--------|
| `lib/services/file_picker_cleanup.dart` | **New.** `FilePickerCleanup.clearCopies()` calls `FilePicker.clearTemporaryFiles()`. It never throws; on failure it logs the error type only |
| `lib/services/app_import_service.dart` | `pickAndRead`: the pick and read are in `try`, the cleanup in `finally`. The file is fully read into memory before the cleanup, so the password step and review still work |
| `lib/services/export_import_service.dart` | `importAccountsEncrypted`: the same `try … finally` |
| `lib/services/qr_image_service.dart` | Uses the shared helper; its own private cleanup method is removed |
| `lib/main.dart` | `unawaited(FilePickerCleanup.clearCopies())` once at start-up, to remove copies left by an import that was stopped half-way. It does not slow the start |
| `test/services/file_picker_cleanup_test.dart` | **New.** 10 tests with a fake `FilePickerPlatform` (a subclass, so no new test dependency): each of the three imports cleans up after success, after a read error and after a cancelled pick; a failed cleanup never throws and does not hide the import result |
| `docs/security.md` | §4 Sensitive Data Inventory: new "Picked import file" row. §3.1 QR image row points to the helper. §17: the open risk is removed |
| `docs/architecture.md` | Import flow: QR image service and the shared cleanup |

## Security impact

Storage only: leftover copies of imported secret files are removed from the app cache. No new
permission, dependency, network use or input path. Backup export is unchanged: it writes through
the system save screen and keeps no copy.

## Checks

- `dart format` — no changes needed.
- `flutter analyze` — no issues.
- `flutter test` — all 801 tests pass.
- Not yet done: manual check on a phone that `cache/file_picker/` is empty after a backup
  restore and after an Aegis / 2FAS import (for example with Android Studio's Device Explorer).
