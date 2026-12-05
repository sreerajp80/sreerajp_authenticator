// Author: Sreeraj P
// Description: P2P LAN sync UI. The sender hosts (Server Details + Sync tabs, see
//   SendToDeviceView); the receiver joins by scanning the QR or typing the host
//   IP, port, and pairing code. See docs/security.md.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:sreerajp_authenticator/l10n/app_localizations.dart';
import 'package:sreerajp_authenticator/widgets/sync_error_text.dart';

import 'package:sreerajp_authenticator/providers/account_provider.dart';
import 'package:sreerajp_authenticator/providers/settings_provider.dart';
import 'package:sreerajp_authenticator/providers/sync_provider.dart';
import 'package:sreerajp_authenticator/providers/theme_provider.dart';
import 'package:sreerajp_authenticator/services/p2p_sync_service.dart';
import 'package:sreerajp_authenticator/screens/optical_sync_screen.dart';
import 'package:sreerajp_authenticator/screens/send_to_device_screen.dart';
import 'package:sreerajp_authenticator/screens/sync_qr_scanner_screen.dart';

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  /// Localized strings. Read only while the screen is mounted.
  AppLocalizations get _l10n => AppLocalizations.of(context);
  final _hostIpController = TextEditingController();
  final _portController = TextEditingController();
  final _codeController = TextEditingController();

  bool _showJoinForm = false;
  SyncProvider? _syncProvider;
  SettingsProvider? _settingsProvider;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncProvider = context.read<SyncProvider>();
    // Suppress idle/background auto-lock while on this screen so a host waiting
    // for a peer (or an in-flight transfer) is not locked out mid-sync.
    _settingsProvider ??= context.read<SettingsProvider>()
      ..setSyncInProgress(true);
  }

  @override
  void dispose() {
    // Tear down any active listener when leaving the screen.
    _syncProvider?.reset();
    _settingsProvider?.setSyncInProgress(false);
    _hostIpController.dispose();
    _portController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _startHosting() async {
    final idleTimeout = context.read<SettingsProvider>().syncHostIdleTimeout;
    await context.read<SyncProvider>().startHosting(
      idleTimeoutSeconds: idleTimeout,
    );
  }

  Future<void> _join() async {
    final hostIp = _hostIpController.text.trim();
    final portText = _portController.text.trim();
    final code = _codeController.text.trim();

    if (hostIp.isEmpty) {
      _showMessage(_l10n.errorEnterHostIp, isError: true);
      return;
    }
    final port = int.tryParse(portText);
    if (port == null || port < 1 || port > 65535) {
      _showMessage(_l10n.errorEnterPort, isError: true);
      return;
    }
    if (P2pSyncService.normalizeCode(code).isEmpty) {
      _showMessage(_l10n.errorEnterPairingCode, isError: true);
      return;
    }

    final accountsProvider = context.read<AccountsProvider>();
    final settingsProvider = context.read<SettingsProvider>();
    final themeProvider = context.read<ThemeProvider>();

    await context.read<SyncProvider>().joinSync(
      hostIp: hostIp,
      port: port,
      code: code,
      importData: (data) => accountsProvider.importData(data),
      applySettings: (settings, {required overwrite}) =>
          settingsProvider.applySyncedSettings(
            settings,
            overwrite: overwrite,
            theme: themeProvider,
          ),
    );
  }

  Future<void> _scanQr() async {
    final result = await Navigator.of(context).push<SyncQrResult>(
      MaterialPageRoute(builder: (_) => const SyncQrScannerScreen()),
    );
    if (result == null || !mounted) return;

    _hostIpController.text = result.ipAddress;
    _portController.text = result.port.toString();
    _codeController.text = result.code;
    await _join();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<SettingsProvider>(
      builder: (context, settingsProvider, child) {
        // Auto-pop (and tear down the listener via dispose) if the app locks.
        if (settingsProvider.isAppLockEnabled && settingsProvider.isLocked) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && Navigator.canPop(context)) {
              Navigator.pop(context);
            }
          });
        }

        return Consumer<SyncProvider>(
          builder: (context, syncProvider, child) {
            final isHosting = syncProvider.state is SyncHosting;
            return Scaffold(
              appBar: AppBar(
                title: Text(
                  isHosting ? _l10n.titleSendToDevice : _l10n.titleSyncDevice,
                ),
              ),
              body: _buildBody(context, syncProvider.state),
            );
          },
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, SyncState state) {
    return switch (state) {
      SyncHosting() => SendToDeviceView(state: state),
      SyncConnecting() => _buildProgress(_l10n.descConnectingToHost),
      SyncWaitingForSender() => _buildWaitingForSender(context),
      SyncSyncing() => _buildProgress(_l10n.descReceiving),
      SyncCompleted() => _buildCompleted(context, state),
      SyncError() => _buildError(context, state),
      SyncOpticalTransmitting() =>
        _showJoinForm ? _buildJoinForm(context) : _buildMenu(context),
      SyncOpticalReceiving() =>
        _showJoinForm ? _buildJoinForm(context) : _buildMenu(context),
      SyncIdle() =>
        _showJoinForm ? _buildJoinForm(context) : _buildMenu(context),
    };
  }

  Widget _buildMenu(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.wifi, color: theme.colorScheme.onPrimaryContainer),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    _l10n.descP2pInfo,
                    style: TextStyle(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: _iconBox(
              context,
              Icons.upload,
              theme.colorScheme.primaryContainer,
              theme.colorScheme.onPrimaryContainer,
            ),
            title: Text(_l10n.labelSendOverWifi),
            subtitle: Text(_l10n.descSendOverWifi),
            trailing: const Icon(Icons.chevron_right),
            onTap: _startHosting,
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: _iconBox(
              context,
              Icons.download,
              theme.colorScheme.secondaryContainer,
              theme.colorScheme.onSecondaryContainer,
            ),
            title: Text(_l10n.labelReceiveOverWifi),
            subtitle: Text(_l10n.descReceiveOverWifi),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _showJoinForm = true),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          _l10n.descOpticalSectionHeader.toUpperCase(),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: _iconBox(
              context,
              Icons.sensors,
              theme.colorScheme.tertiaryContainer,
              theme.colorScheme.onTertiaryContainer,
            ),
            title: Text(_l10n.labelOpticalSend),
            subtitle: Text(_l10n.descOpticalSend),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const OpticalSyncScreen(
                    initialMode: OpticalSyncMode.transmit,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: _iconBox(
              context,
              Icons.qr_code_scanner,
              theme.colorScheme.surfaceContainerHighest,
              theme.colorScheme.onSurfaceVariant,
            ),
            title: Text(_l10n.labelOpticalReceive),
            subtitle: Text(_l10n.descOpticalReceive),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const OpticalSyncScreen(
                    initialMode: OpticalSyncMode.receive,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildJoinForm(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          _l10n.descScanOtherQrHeader.toUpperCase(),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(_l10n.actionScanQrCode),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
          onPressed: _scanQr,
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                _l10n.labelOrEnterManually,
                style: theme.textTheme.bodySmall,
              ),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _hostIpController,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _l10n.labelHostIp,
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.lan),
            hintText: 'e.g. 192.168.1.42',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _portController,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _l10n.labelPort,
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.numbers),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _codeController,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            labelText: _l10n.labelPairingCode,
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.vpn_key),
          ),
        ),
        const SizedBox(height: 24),
        ElevatedButton.icon(
          icon: const Icon(Icons.sync),
          label: Text(_l10n.actionConnectReceive),
          onPressed: _join,
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() => _showJoinForm = false),
          child: Text(_l10n.actionBack),
        ),
      ],
    );
  }

  Widget _buildProgress(String label) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(label),
        ],
      ),
    );
  }

  Widget _buildWaitingForSender(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.link, size: 56, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(_l10n.titleConnected, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(_l10n.descWaitingForSender, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            const CircularProgressIndicator(),
          ],
        ),
      ),
    );
  }

  Widget _buildCompleted(BuildContext context, SyncCompleted state) {
    final theme = Theme.of(context);
    final summary = state.summary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(_l10n.titleSyncComplete, style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            ..._summaryLines(context, summary),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                context.read<SyncProvider>().reset();
                setState(() => _showJoinForm = false);
              },
              child: Text(_l10n.actionDone),
            ),
          ],
        ),
      ),
    );
  }

  /// One line per synced category, phrased for the sender or the receiver.
  List<Widget> _summaryLines(BuildContext context, SyncSummary s) {
    final theme = Theme.of(context);
    final lines = <String>[];

    if (s.isHost) {
      if (s.includedAccounts) lines.add(_l10n.descSentAccounts(s.accounts));
      if (s.includedSettings) lines.add(_l10n.descSentSettings(s.settings));
    } else {
      if (s.includedAccounts) {
        lines.add(
          s.accountsSkipped > 0
              ? _l10n.descAddedAccountsSkipped(s.accounts, s.accountsSkipped)
              : _l10n.descAddedAccounts(s.accounts),
        );
      }
      if (s.includedSettings) {
        lines.add(_l10n.descAppliedSettings(s.settings));
      }
    }

    if (lines.isEmpty) lines.add(_l10n.descNothingToSync);

    return [
      for (final line in lines)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Flexible(child: Text(line, style: theme.textTheme.bodyMedium)),
            ],
          ),
        ),
    ];
  }

  Widget _buildError(BuildContext context, SyncError state) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(_l10n.titleSyncFailed, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(syncErrorText(_l10n, state), textAlign: TextAlign.center),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                context.read<SyncProvider>().reset();
                setState(() => _showJoinForm = false);
              },
              child: Text(_l10n.actionBack),
            ),
          ],
        ),
      ),
    );
  }

  Widget _iconBox(BuildContext context, IconData icon, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, color: fg),
    );
  }
}
