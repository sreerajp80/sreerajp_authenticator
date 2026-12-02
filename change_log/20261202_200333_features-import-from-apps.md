# Features screen: "Import from other apps" card

Implements plan: `plans/20261202_200024_features-import-from-apps.md`

## What changed

- `lib/screens/features_screen.dart` — new card in the "Sync & backup" group, after
  "Safe import": title `descFeatures104`, description `descFeatures105`, icon
  `Icons.move_down_outlined`, chips `descFeatures106`–`108`.
- `lib/l10n/app_en.arb` — new keys `descFeatures104`–`108`, each with an `@` description.
- `lib/l10n/app_ml.arb`, `lib/l10n/app_sa.arb` — same keys with Malayalam and Sanskrit text.
- `lib/l10n/app_localizations*.dart` — regenerated with `flutter gen-l10n`.

English text: "Import from other apps" / "Import from other authenticator apps (supported
apps listed in Help)." Chips: "Review before import", "Password-protected files",
"Skips duplicates". No other app is named, on purpose; Help names the supported ones.

## Checks

- `flutter analyze`: no issues.
- `flutter test`: all 801 tests passed (includes translation parity, label length and
  screen accessibility tests in all three languages).

## Translations to review

The Malayalam and Sanskrit lines are drafts and need a review by a fluent reader:

- ml: മറ്റ് ആപ്പുകളിൽ നിന്ന് / മറ്റ് ഓതന്റിക്കേറ്റർ ആപ്പുകളിൽ നിന്ന് അക്കൗണ്ടുകൾ ഇറക്കുമതി
  ചെയ്യാം (പിന്തുണയുള്ള ആപ്പുകൾ സഹായത്തിൽ കാണാം). / ഇറക്കും മുൻപ് പരിശോധന /
  രഹസ്യവാക്കുള്ള ഫയലുകൾ / ഇരട്ടിപ്പുകൾ ഒഴിവാക്കും
- sa: अन्यानुप्रयोगेभ्यः आनयनम् / अन्येभ्यः प्रमाणीकरणानुप्रयोगेभ्यः विवरणानि आनेतुं
  शक्यन्ते (समर्थिताः अनुप्रयोगाः साहाय्ये सूचिताः)। / आनयनात् पूर्वं परीक्षा /
  गुप्तशब्दरक्षिताः सञ्चिकाः / द्विरुक्तयः त्यज्यन्ते
