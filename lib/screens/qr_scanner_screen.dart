// Author: Sreeraj P
// Created: 2025 September 25
// Description: Screen to scan QR codes for adding new accounts.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:sreerajp_authenticator/l10n/app_localizations.dart';

import 'package:sreerajp_authenticator/models/account.dart';
import 'package:sreerajp_authenticator/providers/account_provider.dart';
import 'package:sreerajp_authenticator/services/google_migration_service.dart';
import 'package:sreerajp_authenticator/services/otp_service.dart';
import 'package:sreerajp_authenticator/services/qr_image_service.dart';
import 'package:sreerajp_authenticator/utils/app_logger.dart';
import 'package:sreerajp_authenticator/widgets/qr_camera_view.dart';
import 'package:sreerajp_authenticator/screens/import_review_screen.dart';

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final QrCameraController controller = QrCameraController();

  bool isProcessing = false;

  /// True while the image picker is open or an image is being read.
  bool _readingImage = false;

  /// The QR codes scanned so far from a Google Authenticator export.
  final GoogleMigrationCollector _migration = GoogleMigrationCollector();

  @override
  void dispose() {
    _migration.clear();
    super.dispose();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  void _processMigrationCode(String code) {
    final l10n = AppLocalizations.of(context);

    final GoogleMigrationBatch batch;
    try {
      batch = GoogleMigrationService.parse(code);
    } on GoogleMigrationException catch (e) {
      // The exception holds only a code, so this logs no scanned data.
      AppLogger.error('Failed to read a migration QR code', e);
      _showError(l10n.errorMigrationInvalid);
      return;
    }

    switch (_migration.add(batch)) {
      case GoogleMigrationAddResult.repeated:
        return;
      case GoogleMigrationAddResult.otherExport:
        _showError(l10n.errorMigrationOtherExport);
        return;
      case GoogleMigrationAddResult.added:
        if (_migration.isComplete) {
          _openMigrationReview();
        } else {
          setState(() {});
        }
    }
  }

  void _openMigrationReview() {
    Navigator.of(context).pushReplacement<bool, bool>(
      MaterialPageRoute(
        builder: (_) => ImportReviewScreen(entries: _migration.entries),
      ),
    );
  }

  Future<void> _continueWithScanned() async {
    final l10n = AppLocalizations.of(context);
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.titleQrCodesMissing),
        content: Text(
          l10n.descMigrationPartial(_migration.scanned, _migration.total),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.actionContinue),
          ),
        ],
      ),
    );
    if (proceed == true && mounted) _openMigrationReview();
  }

  /// Reads the QR codes in an image the user picks, and handles each one
  /// like a camera scan.
  Future<void> _scanFromImage() async {
    if (_readingImage || isProcessing) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _readingImage = true);
    try {
      final texts = await QrImageService.pickAndRead();
      if (!mounted || texts == null) return;
      for (final text in texts) {
        // An account code closes the screen; stop there.
        if (!mounted) return;
        _processQRCode(text);
      }
    } on QrImageException catch (e) {
      if (!mounted) return;
      _showError(switch (e.code) {
        QrImageErrorCode.tooLarge => l10n.errorQrImageTooLarge,
        QrImageErrorCode.unreadable => l10n.errorQrImageUnreadable,
        QrImageErrorCode.noQrCode => l10n.errorQrImageNone,
      });
    } finally {
      if (mounted) setState(() => _readingImage = false);
    }
  }

  void _processQRCode(String? code) async {
    if (code == null || isProcessing) return;
    if (GoogleMigrationService.isMigrationLink(code)) {
      _processMigrationCode(code);
      return;
    }
    final l10n = AppLocalizations.of(context);

    setState(() {
      isProcessing = true;
    });

    try {
      final parsedAccount = OTPService.parseOtpAuthUri(code);
      if (parsedAccount == null) {
        throw const _QrCodeError(missingSecret: false);
      }

      if (parsedAccount.secret.isEmpty) {
        throw const _QrCodeError(missingSecret: true);
      }

      final account = parsedAccount.copyWith(
        id: DateTime.now().millisecondsSinceEpoch,
      );

      final accountsProvider = context.read<AccountsProvider>();
      await accountsProvider.addAccount(account);

      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.descAccountAddedName(_displayName(account))),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      AppLogger.error('Failed to process QR code', e);
      if (mounted) {
        final message = e is _QrCodeError
            ? (e.missingSecret ? l10n.errorQrNoSecret : l10n.errorQrInvalid)
            : l10n.errorAddAccountFailed;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          isProcessing = false;
        });
      }
    }
  }

  /// "Issuer (name)" or just the name, for the success message.
  String _displayName(Account account) => account.issuer != null
      ? '${account.issuer} (${account.name})'
      : account.name;

  void _showManualEntryDialog() {
    final l10n = AppLocalizations.of(context);
    // Controllers for text fields
    final accountNameController = TextEditingController();
    final secretController = TextEditingController();
    final issuerController = TextEditingController();

    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        bool isLoading = false;

        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return AlertDialog(
              title: Text(l10n.titleAddAccountManually),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: accountNameController,
                      decoration: InputDecoration(
                        labelText: l10n.labelAccountNameRequired,
                        hintText: l10n.descAccountNameHint,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: secretController,
                      decoration: InputDecoration(
                        labelText: l10n.labelSecretKeyRequired,
                        hintText: l10n.descSecretKeyHint,
                      ),
                      textCapitalization: TextCapitalization.characters,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: issuerController,
                      decoration: InputDecoration(
                        labelText: l10n.labelIssuerOptional,
                        hintText: l10n.descIssuerHint,
                      ),
                    ),
                    if (isLoading)
                      const Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: CircularProgressIndicator(),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isLoading
                      ? null
                      : () {
                          Navigator.of(context).pop();
                        },
                  child: Text(l10n.actionCancel),
                ),
                ElevatedButton(
                  onPressed: isLoading
                      ? null
                      : () async {
                          final accountName = accountNameController.text.trim();
                          final secret = secretController.text.trim();
                          final issuer = issuerController.text.trim();

                          if (accountName.isEmpty || secret.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(l10n.errorNameAndSecretRequired),
                                backgroundColor: Colors.orange,
                              ),
                            );
                            return;
                          }

                          setState(() {
                            isLoading = true;
                          });

                          try {
                            final account = Account(
                              id: DateTime.now().millisecondsSinceEpoch,
                              name: accountName,
                              type: 'totp',
                              issuer: issuer.isEmpty ? null : issuer,
                              secret: secret,
                              digits: 6,
                              period: 30,
                              algorithm: 'SHA1', // ✅ ADDED
                            );

                            // Get providers and navigators before async
                            final accountsProvider = dialogContext
                                .read<AccountsProvider>();
                            final navigator = Navigator.of(dialogContext);
                            final scaffoldMessenger = ScaffoldMessenger.of(
                              dialogContext,
                            );

                            await accountsProvider.addAccount(account);

                            // Use the stored references after async operation
                            navigator.pop(); // Close dialog

                            // Check if parent route is still mounted before popping
                            if (context.mounted) {
                              Navigator.of(context)
                                  .pop(true); // Close scanner screen
                            }

                            scaffoldMessenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  l10n.descAccountAddedName(
                                    _displayName(account),
                                  ),
                                ),
                                backgroundColor: Colors.green,
                              ),
                            );
                          } catch (e) {
                            AppLogger.error(
                              'Failed to add account manually',
                              e,
                            );
                            setState(() {
                              isLoading = false;
                            });

                            // Store scaffold messenger before showing error
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(l10n.errorAddAccountFailed),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: Text(l10n.actionAdd),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.titleScanQrCode),
        actions: [
          IconButton(
            icon: const Icon(Icons.image_outlined),
            onPressed: _readingImage ? null : _scanFromImage,
            tooltip: l10n.tooltipQrFromImage,
          ),
          IconButton(
            icon: const Icon(Icons.flash_on),
            onPressed: () => controller.toggleTorch(),
            tooltip: l10n.tooltipToggleFlash,
          ),
          IconButton(
            icon: const Icon(Icons.flip_camera_ios),
            onPressed: () => controller.switchCamera(),
            tooltip: l10n.tooltipSwitchCamera,
          ),
        ],
      ),
      body: Stack(
        children: [
          QrCameraView(controller: controller, onCode: _processQRCode),

          // Overlay
          Container(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.5),
            ),
            child: Stack(
              children: [
                Center(
                  child: Container(
                    width: 250,
                    height: 250,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: theme.colorScheme.primary,
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),

                // Instructions
                Positioned(
                  bottom: 100,
                  left: 0,
                  right: 0,
                  child: Column(
                    children: [
                      Text(
                        l10n.descPositionQr,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          l10n.descQrImageHint,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      if (!_migration.isEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          l10n.descMigrationProgress(
                            _migration.scanned,
                            _migration.total,
                          ),
                          style: const TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _continueWithScanned,
                          child: Text(l10n.actionContinue),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 40),
                        child: ElevatedButton.icon(
                          onPressed: _showManualEntryDialog,
                          icon: const Icon(Icons.keyboard),
                          label: Text(l10n.actionEnterManually),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(double.infinity, 48),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (isProcessing)
            Container(
              color: Colors.black54,
              child: const Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}

/// A scanned QR code that is not a usable authenticator code. The screen
/// turns it into a localized message.
class _QrCodeError implements Exception {
  final bool missingSecret;

  const _QrCodeError({required this.missingSecret});
}
