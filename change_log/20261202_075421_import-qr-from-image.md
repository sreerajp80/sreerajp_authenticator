# Change log: Import QR code from an image

Implements plan: `plans/20261202_073904_import-qr-from-image.md`

## Why

Most users move from Google Authenticator to this app on the same phone. The camera cannot see
its own screen, and Google Authenticator blocks screenshots of its export screen. Now the user
can read the QR code from a picture instead (for example a photo of the screen taken with
another device and sent to the phone).

## What changed

| File | Change |
|------|--------|
| `lib/services/qr_image_service.dart` | **New.** `QrImageService.pickAndRead()` opens the system picker (images only), checks the size, decodes every QR code on the device with `flutter_zxing` (`BarcodeReader.readAll`, QR only, photo settings), and always deletes the picker's cached copy (`FilePicker.clearTemporaryFiles()`). Errors are `QrImageException` with a code only (`tooLarge`, `unreadable`, `noQrCode`). `readFile` / `readBytes` take an optional test decoder |
| `lib/utils/constants.dart` | `qrImageMaxFileBytes` = 32 MB |
| `lib/screens/qr_scanner_screen.dart` | New "Scan from image" app-bar button. Each decoded text goes into the existing `_processQRCode`, so Google export parts from images and from the camera share one collector. Short hint under the framing text, including "delete the image afterwards" |
| `lib/screens/help/getting_started_help_screen.dart` | New bullet `helpStart17` in the QR section |
| `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb` + generated files | New keys: `tooltipQrFromImage`, `errorQrImageNone`, `errorQrImageUnreadable`, `errorQrImageTooLarge`, `descQrImageHint`, `helpStart17`. The tool that inserted the keys also normalised the spacing of one existing ML and SA line (`errorRestoreFailed`); the text is unchanged |
| `test/services/qr_image_service_test.dart` | **New.** 10 tests: de-duplication and order, no QR code, not an image, other decoder errors, size limit checked before reading, missing file, and two tests with the real QR engine (a generated PNG holding a Google export link; non-image bytes) |
| `docs/features.md` | QR scanner: "Scan from image" |
| `docs/security.md` | §3.1 input table: new "QR image (file picker)" row. §17: new risk — the backup and Aegis / 2FAS imports do not yet delete the picker's cached copy |

## Security impact

New untrusted input (a user-picked image), size-checked before reading, decoded on the device,
then sent through the same parsers as a camera scan. No new permission, dependency or network
use. The picker's cache copy is deleted after every pick; the user's own original picture is not
touched, so the hint tells them to delete it.

## Checks

- `dart format` — done.
- `flutter analyze` — no issues.
- `flutter test` — all 791 tests pass.
- Not yet done: manual test on a phone (photo of a single `otpauth://` QR; a 2+ part Google
  export from photos; a photo with no QR code; check the app cache has no leftover copy).

## Translations to review

New Malayalam and Sanskrit strings were written for this change and should be checked by a
fluent reader:
- `tooltipQrFromImage` — ML "ചിത്രം സ്കാൻ ചെയ്യുക", SA "चित्रात् अवलोकनम्".
- `descQrImageHint` and `helpStart17` (longer sentences) in both languages. SA uses
  `चित्रचिह्नम्` for "picture icon" and `छायाचित्रम्` for "photo".

## Follow-up (not done here)

- Backup import and Aegis / 2FAS import should also call `FilePicker.clearTemporaryFiles()`
  after reading (noted in `docs/security.md` §17).
