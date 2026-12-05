# Change log — Audit fixes and stale-code cleanup

Implements [`plans/20261205_231529_audit-fixes-and-cleanup.md`](../plans/20261205_231529_audit-fixes-and-cleanup.md).

## Checks

- `dart format --set-exit-if-changed .`: clean.
- `flutter analyze`: no issues (with the new `always_use_package_imports` lint).
- `flutter test`: 806 tests passed. The count is 4 lower than before because the tests of the
  removed helpers went with them (one parser test was rewritten, not lost).
- Not done: a phone test of the lock (see "Still to check" below). No Gradle build was run.

## Phase 1 — Auto-lock

Behaviour now:

- Leaving the app locks it at once (unchanged).
- While the app is open, it locks after the set time **without a touch** on any screen. Before,
  it locked that long after unlock or resume, even while the user kept touching it.
- The 0 option keeps its real meaning (no idle lock, lock only when leaving), and is now labelled
  that way: "Only when leaving".

Changes:

- `lib/providers/settings_provider.dart`: `resetActivityTimer()` replaced by `recordActivity()`
  (memory only, no disk write per touch). When the timer fires, it checks the time since the last
  touch and waits again for the rest if that time is not up. `checkAndLockApp()` and
  `_checkAutoLock()` deleted. Optional `nowMs` clock and a `@visibleForTesting checkIdleLock()` for
  tests. The timeout must be one of `AppConstants.autoLockTimeoutOptions` (local setting, saved
  value and synced value).
- `lib/utils/constants.dart`: `autoLockTimeoutOptions` (0, 30, 60, 300, 600) and
  `defaultAutoLockTimeout` (60).
- `lib/main.dart`: one `Listener(onPointerDown)` in `MaterialApp.builder` notes every touch.
- `lib/screens/home_screen.dart`: removed the 12 per-control `_onUserInteraction()` calls, the
  wrapping `GestureDetector`, and the second pause/resume observer. The search box still calls
  `recordActivity()`, because on-screen keyboard taps are not touches in the app.
- `lib/screens/security_screen.dart`: options list from the constant; new label key.
- ARB: `labelLockImmediately` renamed to `labelLockOnLeaveOnly`; `helpLock07` reworded in all three
  languages. `flutter gen-l10n` run.
- `docs/security.md` §7.1 and `docs/features.md` corrected (they wrongly described a grace period
  after leaving the app).
- Tests: `test/providers/settings_provider_test.dart` has a new "idle auto-lock" group (touch keeps
  it open, no touch locks, 0 never idle-locks, leaving always locks, sync holds the lock, bad values
  ignored).

## Phase 2 — Other bugs

- **Theme sync**: the theme copy in `SettingsProvider` (`_themeMode`, `_isDarkMode`, `themeMode`,
  `isDarkMode`, `setThemeMode`, `_updateDarkMode`) is removed. `syncableSettingsSnapshot` and
  `applySyncedSettings` take the `ThemeProvider`, so the real current theme is sent, and a
  received theme shows at once. The three sync screens pass it in. Same prefs key
  (`ThemeProvider.themeModeKey`), so no data change.
- **Theme index guard**: `ThemeProvider.themeModeFromIndex` falls back to system for a missing or
  out-of-range saved value.
- **Accounts load once**: no load in the `AccountsProvider` constructor or in the start-up widget;
  `HomeScreen` (shown only when unlocked) is the one loader.
- **No second sort**: `loadAccounts` keeps the SQL order (`sortOrder, createdAt`).
- **Order save**: `reorderAccounts` is now `async`, saves through the new
  `DatabaseService.updateSortOrders` (one transaction, one batch), and reloads on failure.
- `isPreDecrypting` removed (only tests read it).
- Tests: new tests for 40 accounts with the same `sortOrder`, for the order save, for reading the
  theme from prefs at once, and for the bad theme index. Tests that relied on the constructor load
  now call `loadAccounts()`.

## Phase 3 — Stale cleanup

- **Inter font**: no longer shipped (about 1.2 MB less). See "Changed from the plan".
- **App icon PNGs**: `pubspec.yaml` lists only `assets/icons/brands/`; the PNGs stay in
  `assets/icons/` for `flutter_launcher_icons`.
- **Test-only code removed**: `OTPService.generateOtpAuthUri`, `OTPService.getRemainingSeconds`,
  `SettingsProvider.checkAndLockApp`, `AccountsProvider.isPreDecrypting`, `AppFlavorConfig.isProd`,
  `environmentName`, `appName`, the four `AppConstants` name constants, `AppTheme.lightTheme` and
  `darkTheme`. Tests updated; the `otpauth://` parser keeps its coverage with fixed URIs.
- **Headers**: the old `// File Path: sreerajp_authenticator/...` and `// Last Modified:` lines
  removed from 70 files.
- `_hexRegex` typo fixed (`[0-9A-F]`).
- `docs/implementation_progress.md` brought up to date; `docs/features.md`,
  `docs/project_structure.md` and `docs/architecture.md` corrected.
- `.claude/settings.json`: the test hook now uses `$CLAUDE_PROJECT_DIR` instead of a deleted folder
  and a fixed drive path.

## Phase 4 — Improvements

- `analysis_options.yaml`: `always_use_package_imports`; `dart fix` changed 201 imports in 54 files.
- `lib/main.dart` is now about 150 lines: the splash screen moved to
  `lib/screens/splash_screen.dart` (`SplashScreen`) and the lock/home switch with the lifecycle
  handling to `lib/screens/app_root.dart` (`AppRoot`).
- `MaterialApp` rebuilds only on theme or language changes (`Consumer2`), not on every lock change.
- The theme is read before `runApp` (`ThemeProvider(prefs: prefs)`), so it does not flash.
- `Account` fields are `final`, and `tags` is an unmodifiable list.

## Changed from the plan

- **Inter font moved, not deleted.** The accessibility tests load the Inter files to measure text
  widths (as a stand-in for the phone's own font). The files moved to `test/fonts/` with their
  licence, and `test/accessibility/screen_harness.dart` reads them from there. The app no longer
  declares or ships them, which was the aim.
- **Also removed `AppFlavorConfig.appName`** and `AppConstants.appNameProd/appNameDev`: only tests
  used them; the real app name comes from `assets/config/app_config.json`.

## Translations to review

Flagged under the language pack rules:

| Key | Malayalam | Sanskrit |
|---|---|---|
| `labelLockOnLeaveOnly` | ആപ്പ് വിടുമ്പോൾ മാത്രം | अनुप्रयोगत्यागे एव |
| `helpLock07` (second sentence) | തുറന്നിരിക്കുമ്പോൾ, സ്വയം ലോക്ക് സമയത്തേക്ക് സ്ക്രീനിൽ തൊട്ടില്ലെങ്കിലും പൂട്ടും. | उद्घाटितावस्थायां स्वतालनकालपर्यन्तं पटलस्पर्शाभावे अपि ताल्यते। |

## Known limits

- Typing on the on-screen keyboard is not a touch in the app. Only the home search box counts it.
  Tapping into any field does count.
- The fixed test hook runs the full suite (about 90 seconds) after every Dart edit by an agent,
  with a 120-second limit.

## Still to check (by hand, on a phone)

1. Set auto-lock to 30 s, keep scrolling for over a minute: the app must stay open.
2. Stop touching for 30 s: it must lock.
3. Leave the app and come back at once: it must be locked.
4. "Only when leaving": no lock while open; locks on leaving.
5. Sync a theme to a second phone: it must change at once.
