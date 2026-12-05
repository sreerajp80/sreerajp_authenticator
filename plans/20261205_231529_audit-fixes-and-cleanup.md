# Audit fixes and stale-code cleanup

**Status:** completed

**Security impact:** Changes app-lock timing (`SettingsProvider`) and the sync settings path. The
lock is not weakened: leaving the app still locks at once, as today. The idle lock while the app
is open becomes stricter and correct (it counts time since the last touch). Synced settings get
stricter checks. Removes unused code and one unused font. No new permission, dependency, network
use or storage change. Touches `.claude/settings.json` (a committed tool config), not a platform
folder.

## What the issue is

A read-only audit (`flutter analyze`: 0 issues, `dart format`: clean) found these problems.

### Bugs

| # | Problem | Where |
|---|---|---|
| 1 | The idle auto-lock fires N seconds after unlock or resume, even while the user keeps touching the screen. `resetActivityTimer()` saves the time of the touch, but the running `Timer` is never moved, and its callback locks without checking that time again. Touches are only seen on the home screen. The "Immediately" option (0) turns the idle lock off, so the label says the opposite of what it does | `lib/providers/settings_provider.dart`, `lib/screens/home_screen.dart` |
| 2 | `docs/security.md` §7.1 and `docs/features.md` say the timeout is a grace period after leaving the app. The code and the in-app help (`helpLock07`) lock at once on leaving. The docs are wrong | docs |
| 3 | Theme sync uses a second copy of the theme inside `SettingsProvider`, read once at start-up. The real theme is in `ThemeProvider`. Sending sends the start-up value; a received theme shows only after a restart | `lib/providers/settings_provider.dart` |
| 4 | Accounts are loaded (and every secret decrypted) three times at start-up: in the `AccountsProvider` constructor, in `_AppInitializer`, and in `HomeScreen`. `HomeScreen` also repeats the pause/resume handling of `_AppRoot`, so both run twice | `lib/main.dart`, `lib/screens/home_screen.dart`, `lib/providers/account_provider.dart` |
| 5 | `reorderAccounts` starts the save without `await` or error handling, and writes one row at a time. An error is unhandled and a half-saved order is possible | `lib/providers/account_provider.dart`, `lib/services/database_service.dart` |
| 6 | The provider sorts accounts by `sortOrder` again after SQL already sorted by `sortOrder, createdAt`. Dart's sort is not stable, so with 33+ accounts that share a `sortOrder` (imports give 0) the order can change | `lib/providers/account_provider.dart` |
| 7 | A synced auto-lock value can be any number ≥ 0, not one of the menu values. A bad saved theme index crashes `ThemeMode.values[i]` | `lib/providers/settings_provider.dart`, `lib/providers/theme_provider.dart` |

### Stale files and code

| # | Item |
|---|---|
| 8 | `.claude/settings.json`: the hook changes into the deleted `sreerajp_authenticator/` folder, so it never runs, and it holds an absolute local drive path in a committed file |
| 9 | Inter font (3 files, 1.2 MB) is declared and shipped but never used (no `fontFamily: 'Inter'`). `docs/features.md` says the app uses it |
| 10 | `assets/icons/app_icon.png` and `app_icon_foreground.png` (136 KB) are shipped because `pubspec.yaml` lists `assets/icons/`. Only `flutter_launcher_icons` needs them, at dev time |
| 11 | Code used only by tests: `OTPService.generateOtpAuthUri`, `OTPService.getRemainingSeconds`, `SettingsProvider.checkAndLockApp`, `AccountsProvider.isPreDecrypting`, `AppFlavorConfig.isProd` and `environmentName` (+ `AppConstants.environmentNameProd/Dev`), `AppTheme.lightTheme`, and the theme copy in `SettingsProvider` (`_themeMode`, `_isDarkMode`, `isDarkMode`, `setThemeMode`, `_updateDarkMode`) |
| 12 | 70 file headers say `File Path: sreerajp_authenticator/lib/...` (an old folder) with hand-kept "Last Modified" dates that are out of date |
| 13 | `docs/implementation_progress.md` was last updated 2026-10-31 and misses the later work (app imports, QR from image, release script, toolchain 3.50.1) |
| 14 | `_hexRegex` is written `[0-9A-FA-F]` (typo; works only because the input is upper-cased) |

### Improvements

| # | Item |
|---|---|
| 15 | 206 relative imports in 55 `lib/` files break the `package:` import rule. Add the `always_use_package_imports` lint so it stays fixed |
| 16 | `lib/main.dart` is 353 lines. Move the splash screen and `_AppRoot` out, so `main.dart` stays thin |
| 17 | `MaterialApp` is rebuilt on every `SettingsProvider` change, only to pass that provider to `_AppInitializer` |
| 18 | The theme loads after the first frame, so the wrong theme can flash at start. Read it before `runApp`, like the language |
| 19 | `Account` fields are not `final`, but the rules say models are immutable |

## The plan for the fix

### Phase 1 — Auto-lock (items 1, 2)

Chosen behaviour (user decision: "after no touch"):

- **Leaving the app locks at once** — unchanged.
- **While the app is open**, it locks after N seconds **without a touch** on any screen.
- The "Immediately" option (0) keeps today's real meaning, "no idle lock, lock only when leaving",
  and its label changes to say that: English "Only when leaving". Proposed: Malayalam
  "പുറത്തുപോകുമ്പോൾ മാത്രം", Sanskrit "निर्गमने एव" (flagged for review in the change log).

Code:

1. `SettingsProvider`: replace `resetActivityTimer()` with `recordActivity()`. It updates the last
   touch time in memory only (no disk write per touch). The time is saved to disk on pause.
2. The timer callback checks the time since the last touch. If the time is not up, it sets the
   timer again for the time left; otherwise it locks.
3. Add one `Listener(onPointerDown: …)` around the app in the `MaterialApp` builder, so touches on
   every screen, dialog and sheet count.
4. Remove the 15 `_onUserInteraction()` calls and the duplicate pause/resume observer from
   `HomeScreen`. Delete `checkAndLockApp()`.
5. Update `helpLock07` in all three ARB files to say: it locks as soon as you leave; while open, it
   locks when the screen has not been touched for the auto-lock time. Update `labelLockImmediately`.
   Run `flutter gen-l10n`.
6. Fix `docs/security.md` §7.1 and `docs/features.md` to match.
7. Tests in `test/providers/settings_provider_test.dart`: a touch before the timeout moves the lock
   later; no touch locks on time; timeout 0 never idle-locks; leaving always locks.

### Phase 2 — Other bugs (items 3–7)

1. Theme sync goes through `ThemeProvider`: `syncableSettingsSnapshot` and `applySyncedSettings`
   take the `ThemeProvider` (the sync screens pass it in). Remove the theme copy from
   `SettingsProvider` (item 11). Same prefs key, so no data change.
2. Load accounts once: drop the load from the `AccountsProvider` constructor and from `HomeScreen`;
   `_AppInitializer` (not locked) and the unlock path load them.
3. `reorderAccounts` awaits a new `DatabaseService.updateSortOrders` that writes all rows in one
   transaction; errors are caught and logged, and the list is reloaded on failure.
4. Remove the second sort in `loadAccounts` (SQL order already has `createdAt` as tie-break).
5. Accept a synced auto-lock value only if it is one of the menu values. Guard both
   `ThemeMode.values[i]` reads (fall back to system).

### Phase 3 — Stale cleanup (items 8–14)

1. `.claude/settings.json`: point the hook at the project root with a relative path (or delete the
   hook if you prefer).
2. Remove the Inter font: the three TTF files, `OFL-Inter.txt`, the `pubspec.yaml` entry, and the
   claim in `docs/features.md`. The app looks the same, because it never used Inter.
3. In `pubspec.yaml`, list only `assets/icons/brands/` (not `assets/icons/`). The PNGs stay in the
   folder for `flutter_launcher_icons`.
4. Delete the test-only members in item 11 and their tests (`otp_service_test`,
   `app_flavor_config_test`, `theme_contrast_test` / `screen_harness` switch to
   `AppTheme.light(AppAccent.blue)`, `account_provider_test`).
5. Remove the stale `File Path:` / `Last Modified:` header lines (git keeps that history).
6. Bring `docs/implementation_progress.md` up to date.
7. Fix the `_hexRegex` typo.

### Phase 4 — Improvements (items 15–19)

1. Add `always_use_package_imports` to `analysis_options.yaml`; run `dart fix --apply` for it.
2. Move `_AppInitializer`/splash to `lib/screens/splash_screen.dart` and `_AppRoot` to
   `lib/screens/app_root.dart`.
3. `MaterialApp` listens only to `ThemeProvider` and `LocaleProvider`; `_AppInitializer` reads
   `SettingsProvider` itself.
4. Read the saved theme before `runApp` and pass it into `ThemeProvider`.
5. Make `Account` fields `final`.

### Checks

`dart format .`, `flutter analyze` (0 issues), `flutter test` after each phase. A phone test of the
lock: touch for longer than the timeout (must stay open), stop touching (must lock), leave the app
(must lock). No Gradle build is needed unless the user asks.

## Files to be changed

- `lib/providers/settings_provider.dart`, `lib/providers/theme_provider.dart`,
  `lib/providers/account_provider.dart`
- `lib/services/database_service.dart`, `lib/services/otp_service.dart`
- `lib/main.dart`, new `lib/screens/splash_screen.dart`, new `lib/screens/app_root.dart`
- `lib/screens/home_screen.dart`, `lib/screens/sync_screen.dart`,
  `lib/screens/optical_sync_screen.dart`, `lib/screens/send_to_device_screen.dart`
- `lib/config/app_flavor_config.dart`, `lib/utils/constants.dart`, `lib/utils/theme.dart`,
  `lib/models/account.dart`
- `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb`, generated `lib/l10n/app_localizations*.dart`
- The 55 `lib/` files with relative imports, and the 70 files with old headers (header and import
  lines only)
- `pubspec.yaml` (`pubspec.lock` only through `flutter pub get`), `analysis_options.yaml`
- `fonts/Inter-*.ttf`, `fonts/OFL-Inter.txt` (delete)
- `.claude/settings.json`
- `docs/security.md`, `docs/features.md`, `docs/implementation_progress.md`
- Tests: `test/providers/settings_provider_test.dart`, `test/providers/account_provider_test.dart`,
  `test/providers/theme_provider_test.dart`, `test/services/otp_service_test.dart`,
  `test/config/app_flavor_config_test.dart`, `test/accessibility/theme_contrast_test.dart`,
  `test/accessibility/screen_harness.dart`, and any test that uses removed members

## Changes during implementation

- The Inter files moved to `test/fonts/` instead of being deleted, because the accessibility tests
  use them to measure text widths. The app no longer ships them.
- `AppFlavorConfig.appName` and its two constants were also removed (test-only, same as item 11).
- Change log: [`change_log/20261205_233005_audit-fixes-and-cleanup.md`](../change_log/20261205_233005_audit-fixes-and-cleanup.md).
