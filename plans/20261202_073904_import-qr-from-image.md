# Import QR code from an image

**Status:** completed

## What the issue is

The QR scanner reads codes only from the live camera. Most users move from Google Authenticator
to this app **on the same phone**. The camera cannot look at its own screen, and Google
Authenticator blocks screenshots of its export screen. So a one-phone user has no easy way to
get the `otpauth-migration://` QR codes into this app.

If the user can get a **picture** of the QR code onto the phone (for example a photo taken with
another phone or a laptop webcam and sent over, or a QR image a website gave them), the app
should be able to read the QR code from that picture.

## What the user will see

- On the QR scanner screen, a new **"From image"** icon button in the app bar (next to the
  torch and switch-camera buttons), with a localized tooltip.
- Tapping it opens the system file picker, filtered to images.
- The app reads every QR code in the chosen image and sends each one down the **same path as a
  camera scan**:
  - a normal `otpauth://` code is added, as today;
  - a Google export part is added to the collector, and the screen shows "scanned X of Y". The
    user taps the button again for the next part. When all parts are in, the review screen opens.
- If no QR code is found, or the file is not a readable image or is too large, a friendly
  localized message is shown. The app never crashes on a bad file (hard rule 4).
- A short tip on the screen and in Help says: delete the picture afterwards, because it holds
  your secret keys.

## Design

**No new dependency.** `flutter_zxing` 4.0.0 (already used) has `BarcodeReader.readAll(bytes)`,
which decodes a PNG/JPEG on the device and finds every QR code in it. `file_picker` (already
used) opens the system picker with `FileType.image`.

**New service** `lib/services/qr_image_service.dart` (`QrImageService`). Widgets must not handle
file paths (architecture rules), so the service does all file work:
1. `FilePicker.pickFile(type: FileType.image)`. `null` → user cancelled → return `null`.
2. Size check before reading: at most `AppConstants.qrImageMaxFileBytes` (new, 32 MB — phone
   photos can be over the 16 MB backup limit).
3. Read the bytes and decode with a still-image reader: QR only, `tryHarder`, `tryRotate` and
   `tryInvert` on (a photo of a screen can be tilted, and dark-mode screens are inverted). Speed
   matters less than for live frames.
4. **Always** delete the picker's temporary copy afterwards (`FilePicker.clearTemporaryFiles()`
   in a `finally`), and drop the byte buffer. On Android the picker copies the image into the
   app's cache; left there, it would be a plain copy of the secret keys.
5. Returns the list of decoded texts. Throws only `QrImageException` with a code
   (`tooLarge`, `unreadable`, `noQrCode`). The exception never holds the file path or content,
   and nothing from the image is logged.

**Screen change** `lib/screens/qr_scanner_screen.dart`: the new button calls the service, then
passes each decoded text to the existing `_processQRCode`. A small "busy" flag stops a double
tap. The camera keeps running behind; the picker pauses the app, and `QrCameraView` already
closes and reopens the camera on pause/resume.

**Why the button is on the scanner screen** (not a separate menu item): the Google multi-part
collector lives there, so image parts and camera parts can be mixed in one import.

## Files to be changed

| File | Change |
|------|--------|
| `lib/services/qr_image_service.dart` | **New.** Pick, size check, decode, clean up; `QrImageException` + codes |
| `lib/utils/constants.dart` | Add `qrImageMaxFileBytes` |
| `lib/screens/qr_scanner_screen.dart` | "From image" app-bar button; feed results into `_processQRCode`; error messages; short tip |
| `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb` | New keys: `tooltipQrFromImage`, `errorQrImageNone`, `errorQrImageUnreadable`, `errorQrImageTooLarge`, `descQrImageDeleteTip`, one new Help line. Real ML and SA translations; `@key` descriptions in `en` |
| `lib/l10n/*.dart` (generated) | `flutter gen-l10n` |
| `lib/screens/help/getting_started_help_screen.dart` (or the Google import help) | One bullet: one-phone users can import from a picture, then delete it |
| `test/services/qr_image_service_test.dart` | **New.** Decode tests with a generated QR PNG (one code, two codes, Google migration link), no-QR image, non-image bytes, too-large size check. File picking is not unit-tested |
| `docs/features.md` | Mention image import in the QR / Google import section |
| `docs/security.md` | §3.1 input table: new row "QR image (file picker)"; note on the temp copy cleanup |

## Security impact

- **New input path:** an image file chosen by the user, treated as untrusted. Size checked
  before reading; `flutter_zxing` refuses images over 128 megapixels or 65535 px a side (a
  small file cannot claim a huge image); decoded text goes through the same parsers as camera
  scans (`OTPService.parseOtpAuthUri`, `GoogleMigrationService.parse`).
- **No new permission.** `file_picker` uses the system picker and asks for no storage
  permission (`docs/security.md` §11). No new dependency, no network.
- **Secret leftovers:** the picker's cached copy is deleted after every pick. The user's own
  original picture stays where it was; the app cannot and should not delete it, so the tip
  tells the user to delete it.
- `FLAG_SECURE`, logging rules and the import review step are unchanged.

## Out of scope (noted, not changed here)

- The Aegis/2FAS import and backup import also use `file_picker` and never call
  `clearTemporaryFiles()`, so their cached copies may stay in the app cache. This should be
  checked and fixed as its own small change.
- Picking several images at once. One image per tap keeps the code simple; the Google collector
  already shows progress between taps.

## Testing

- `dart format .`, `flutter analyze` (zero issues), `flutter test` (including `test/l10n/`).
- Manual, on a phone (dev flavor): import a photo of a single `otpauth://` QR; import a
  Google export with 2+ parts from photos; pick a photo with no QR; pick a non-image file if the
  picker allows it. Check the app cache has no leftover copy afterwards.
