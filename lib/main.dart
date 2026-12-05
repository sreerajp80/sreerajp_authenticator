// Author: Sreeraj P
// Description: Main entry point for the Authenticator SP app.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sreerajp_authenticator/config/app_config.dart';
import 'package:sreerajp_authenticator/config/app_flavor_config.dart';
import 'package:sreerajp_authenticator/config/locale_config.dart';
import 'package:sreerajp_authenticator/providers/account_provider.dart';
import 'package:sreerajp_authenticator/providers/locale_provider.dart';
import 'package:sreerajp_authenticator/providers/settings_provider.dart';
import 'package:sreerajp_authenticator/providers/sync_provider.dart';
import 'package:sreerajp_authenticator/providers/theme_provider.dart';
import 'package:sreerajp_authenticator/screens/splash_screen.dart';
import 'package:sreerajp_authenticator/services/config_service.dart';
import 'package:sreerajp_authenticator/services/file_picker_cleanup.dart';
import 'package:sreerajp_authenticator/utils/screen_protection.dart';
import 'package:sreerajp_authenticator/utils/theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

  await enableScreenProtection();

  // Read the saved language, theme and the About config before the first
  // frame, so the app never flashes the wrong language or theme
  // (engineering standard §8.4).
  final prefs = await SharedPreferences.getInstance();

  // Protection stays on unless the user turned it off in Settings.
  if (!SettingsProvider.readBlockScreenshots(prefs)) {
    await disableScreenProtection();
  }

  final localeProvider = LocaleProvider(prefs);
  final themeProvider = ThemeProvider(prefs: prefs);
  final appConfig = await ConfigService().load();

  // Removes picker copies left by an import that was stopped half-way.
  unawaited(FilePickerCleanup.clearCopies());

  runApp(
    MyApp(
      localeProvider: localeProvider,
      themeProvider: themeProvider,
      appConfig: appConfig,
    ),
  );
}

class MyApp extends StatelessWidget {
  final LocaleProvider localeProvider;
  final ThemeProvider themeProvider;
  final AppConfig appConfig;

  const MyApp({
    super.key,
    required this.localeProvider,
    required this.themeProvider,
    required this.appConfig,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: localeProvider),
        ChangeNotifierProvider.value(value: themeProvider),
        Provider.value(value: appConfig),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ChangeNotifierProvider(create: (_) => AccountsProvider()),
        // Sync Provider for P2P LAN sync state (lazily created when used)
        ChangeNotifierProvider(create: (_) => SyncProvider()),
      ],
      // Only theme and language rebuild the whole app; lock changes rebuild
      // just the screens below (AppRoot).
      child: Consumer2<ThemeProvider, LocaleProvider>(
        builder: (context, themeProvider, locales, child) {
          return MaterialApp(
            // The OS task title follows the active language (guideline.md §1.8).
            onGenerateTitle: (context) => appConfig.appName.resolve(
              Localizations.localeOf(context).languageCode,
            ),
            debugShowCheckedModeBanner: false,

            // Localization (engineering standard §8.1, §8.4)
            locale: locales.locale,
            supportedLocales: LocaleConfig.supportedLocales,
            localizationsDelegates: LocaleConfig.localizationsDelegates,
            localeResolutionCallback: LocaleConfig.localeResolution,
            builder: (context, child) {
              // Some packages still use package:flutter/material.dart; the bridge
              // gives their widgets the app theme (engineering standard §6.1).
              // It is deprecated on purpose as a temporary migration helper; remove
              // it when those packages move to material_ui (docs/architecture.md §21).
              // ignore: deprecated_member_use
              final bridged = MaterialUiCompatibilityBridge(
                child: child ?? const SizedBox.shrink(),
              );
              // Every touch on any screen, dialog or sheet counts as activity
              // for the idle auto-lock. It only watches; it never blocks a tap.
              final app = Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) =>
                    context.read<SettingsProvider>().recordActivity(),
                child: bridged,
              );
              if (!AppFlavorConfig.instance.showEnvironmentBanner) {
                return app;
              }

              return Banner(
                message: AppFlavorConfig.instance.bannerLabel,
                location: BannerLocation.topEnd,
                color: const Color(0xFFE65100),
                child: app,
              );
            },

            theme: AppTheme.light(themeProvider.accent),
            darkTheme: AppTheme.dark(themeProvider.accent),
            themeMode: themeProvider.themeMode,

            home: const SplashScreen(),
          );
        },
      ),
    );
  }
}
