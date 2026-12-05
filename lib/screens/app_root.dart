// Description: Shows the lock screen or the home screen, and is the one place
// that reacts to the app being paused (left) or resumed.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:sreerajp_authenticator/providers/settings_provider.dart';
import 'package:sreerajp_authenticator/screens/home_screen.dart';
import 'package:sreerajp_authenticator/screens/lock_screen.dart';
import 'package:sreerajp_authenticator/services/otp_service.dart';

class AppRoot extends StatefulWidget {
  const AppRoot({super.key});

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    final settingsProvider = context.read<SettingsProvider>();

    switch (state) {
      case AppLifecycleState.paused:
        // App fully in background — lock now.
        settingsProvider.onAppPaused();
        // Clear decrypted secrets from memory when app is backgrounded.
        OTPService.clearCache();
        break;
      case AppLifecycleState.inactive:
        // Transient state (system dialog, notification shade, incoming call).
        // Do NOT lock here — the app is still partially visible and locking
        // would force re-authentication after every system overlay.
        break;
      case AppLifecycleState.resumed:
        settingsProvider.onAppResumed();
        break;
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<SettingsProvider>(
      builder: (context, settingsProvider, child) {
        if (settingsProvider.isAppLockEnabled && settingsProvider.isLocked) {
          return const LockScreen();
        }
        return const HomeScreen();
      },
    );
  }
}
