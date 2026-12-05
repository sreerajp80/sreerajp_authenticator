import 'package:sreerajp_authenticator/utils/constants.dart';

enum AppFlavor { dev, prod }

class AppFlavorConfig {
  AppFlavorConfig._(this.flavor);

  static final AppFlavorConfig instance = AppFlavorConfig.fromFlavorValue(
    const String.fromEnvironment('FLUTTER_APP_FLAVOR', defaultValue: 'prod'),
  );

  final AppFlavor flavor;

  static AppFlavorConfig fromFlavorValue(String value) {
    return AppFlavorConfig._(_parseFlavor(value));
  }

  static AppFlavor _parseFlavor(String value) {
    switch (value.trim().toLowerCase()) {
      case 'dev':
        return AppFlavor.dev;
      case 'prod':
      default:
        return AppFlavor.prod;
    }
  }

  bool get isDev => flavor == AppFlavor.dev;

  String get bannerLabel {
    if (isDev) {
      return AppConstants.bannerLabelDev;
    }
    return AppConstants.bannerLabelProd;
  }

  bool get showEnvironmentBanner => isDev;

  bool get enableVerboseLogging => isDev;
}
