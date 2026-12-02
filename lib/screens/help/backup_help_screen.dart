// File Path: sreerajp_authenticator/lib/screens/help/backup_help_screen.dart
// Author: Sreeraj P
// Description: User-facing guide for encrypted backups, password protection, and safe restore

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:sreerajp_authenticator/l10n/app_localizations.dart';
import 'package:sreerajp_authenticator/config/app_config.dart';

import '../../providers/settings_provider.dart';

class BackupHelpScreen extends StatelessWidget {
  const BackupHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<SettingsProvider>(
      builder: (context, settingsProvider, child) {
        final l10n = AppLocalizations.of(context);
        final appName = context.read<AppConfig>().appName.resolve(
          Localizations.localeOf(context).languageCode,
        );
        if (settingsProvider.isAppLockEnabled && settingsProvider.isLocked) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted && Navigator.canPop(context)) {
              Navigator.pop(context);
            }
          });
        }

        return Scaffold(
          appBar: AppBar(title: Text(l10n.helpBackup01)),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
            children: [
              _Intro(l10n.helpBackup02),
              const SizedBox(height: 24),

              _Section(
                icon: Icons.file_upload_outlined,
                title: l10n.helpBackup03,
                children: [
                  _Bullet(
                    l10n.helpBackup04(
                      l10n.titleSettings,
                      l10n.titleBackupRestore,
                      l10n.labelCreateEncryptedBackup,
                    ),
                  ),
                  _Bullet(l10n.helpBackup05),
                  _Bullet(l10n.helpBackup06),
                ],
              ),

              _Section(
                icon: Icons.password_outlined,
                title: l10n.helpBackup07,
                children: [
                  _Bullet(l10n.helpBackup08),
                  _Bullet(l10n.helpBackup09(appName)),
                ],
              ),

              _Section(
                icon: Icons.file_download_outlined,
                title: l10n.helpBackup10,
                children: [
                  _Bullet(
                    l10n.helpBackup11(
                      l10n.titleSettings,
                      l10n.titleBackupRestore,
                      l10n.labelRestoreFromBackup,
                    ),
                  ),
                  _Bullet(l10n.helpBackup12),
                  _Bullet(l10n.helpBackup13),
                ],
              ),

              _Section(
                icon: Icons.move_down,
                title: l10n.helpBackup15,
                children: [
                  _Bullet(
                    l10n.helpBackup16(
                      l10n.titleSettings,
                      l10n.titleBackupRestore,
                      l10n.labelImportFromApp,
                    ),
                  ),
                  _Bullet(l10n.helpBackup17),
                  _Bullet(l10n.helpBackup18),
                ],
              ),

              const SizedBox(height: 8),
              _Footer(l10n.helpBackup14),
            ],
          ),
        );
      },
    );
  }
}

class _Intro extends StatelessWidget {
  final String text;
  const _Intro(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        height: 1.5,
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Widget> children;

  const _Section({
    required this.icon,
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  final String text;
  const _Bullet(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  final String text;
  const _Footer(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline_rounded, color: accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
