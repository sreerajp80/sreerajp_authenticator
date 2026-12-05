// Author: Sreeraj P
// Description: Drives the P2P LAN sync UI. On the host (sender) side it binds a
//   listener, holds the authenticated connection open, and pushes the chosen
//   data (Full Sync or a selective incremental sync) when the user acts. On the
//   client (receiver) side it connects, waits for the sender to choose, then
//   imports. Secrets are decrypted with the device key only transiently while
//   building the payload and are never logged.
//   Groups have been removed; accounts and settings are the only sync categories.

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'package:sreerajp_authenticator/models/account.dart';
import 'package:sreerajp_authenticator/providers/account_provider.dart';
import 'package:sreerajp_authenticator/services/encryption_service.dart';
import 'package:sreerajp_authenticator/services/optical_sync_service.dart';
import 'package:sreerajp_authenticator/services/p2p_sync_service.dart';
import 'package:sreerajp_authenticator/utils/app_logger.dart';
import 'package:sreerajp_authenticator/utils/constants.dart';

/// Summary of one completed sync, shown to the user. On the host it reports what
/// was sent; on the client it reports what was added / skipped / applied.
class SyncSummary {
  final bool isHost;

  /// [AppConstants.syncModeFull] or [AppConstants.syncModeIncremental].
  final String mode;

  final bool includedAccounts;
  final bool includedSettings;

  /// Host: accounts sent. Client: accounts newly added.
  final int accounts;

  /// Host: settings sent. Client: settings applied.
  final int settings;

  /// Client only: duplicate accounts skipped (retained on the receiver).
  final int accountsSkipped;

  const SyncSummary({
    required this.isHost,
    required this.mode,
    required this.includedAccounts,
    required this.includedSettings,
    this.accounts = 0,
    this.settings = 0,
    this.accountsSkipped = 0,
  });
}

/// UI state for the sync flow. The host (send) flow lives in [SyncHosting]
/// (which stays visible across the tabbed host screen); the client (receive)
/// flow is the linear Connecting → Waiting → Syncing → Completed sequence.
sealed class SyncState {
  const SyncState();
}

class SyncIdle extends SyncState {
  const SyncIdle();
}

/// Host is listening. Carries the connection details (Server Details tab), the
/// live connection status, and any in-flight send progress (Sync tab).
class SyncHosting extends SyncState {
  final String ipAddress;
  final int port;
  final String code;
  final bool clientConnected;

  /// True while a chosen payload is being pushed to the connected client.
  final bool sending;

  /// Human-readable labels of the categories being sent, for the progress list.
  final List<String> sendingItems;

  const SyncHosting({
    required this.ipAddress,
    required this.port,
    required this.code,
    this.clientConnected = false,
    this.sending = false,
    this.sendingItems = const [],
  });

  SyncHosting copyWith({
    bool? clientConnected,
    bool? sending,
    List<String>? sendingItems,
  }) => SyncHosting(
    ipAddress: ipAddress,
    port: port,
    code: code,
    clientConnected: clientConnected ?? this.clientConnected,
    sending: sending ?? this.sending,
    sendingItems: sendingItems ?? this.sendingItems,
  );
}

class SyncConnecting extends SyncState {
  const SyncConnecting();
}

/// Client has connected and authenticated and is waiting for the sender to
/// choose what to share.
class SyncWaitingForSender extends SyncState {
  const SyncWaitingForSender();
}

class SyncSyncing extends SyncState {
  const SyncSyncing();
}

class SyncCompleted extends SyncState {
  final SyncSummary summary;
  const SyncCompleted(this.summary);
}

/// Why a sync attempt stopped. The screens turn it into localized text
/// (providers hold no UI text).
enum SyncErrorCode {
  hostTimeout,
  hostStartFailed,
  noDeviceConnected,
  nothingSelected,
  syncFailed,
  opticalStartFailed,
  opticalDecodeFailed,
  opticalCodeInvalid,
}

class SyncError extends SyncState {
  final SyncErrorCode code;

  /// The Wi-Fi sync cause, when known (more specific text in the UI).
  final P2pSyncErrorCode? p2pCode;

  /// The optical sync cause, when known (more specific text in the UI).
  final OpticalSyncErrorCode? opticalCode;

  const SyncError(this.code, {this.p2pCode, this.opticalCode});
}

class SyncOpticalTransmitting extends SyncState {
  final String sessionHash;
  final int totalChunks;
  final int currentFrameIndex;
  final int fps;
  final String currentQrData;

  const SyncOpticalTransmitting({
    required this.sessionHash,
    required this.totalChunks,
    required this.currentFrameIndex,
    required this.fps,
    required this.currentQrData,
  });

  SyncOpticalTransmitting copyWith({
    int? currentFrameIndex,
    int? fps,
    String? currentQrData,
  }) => SyncOpticalTransmitting(
    sessionHash: sessionHash,
    totalChunks: totalChunks,
    currentFrameIndex: currentFrameIndex ?? this.currentFrameIndex,
    fps: fps ?? this.fps,
    currentQrData: currentQrData ?? this.currentQrData,
  );
}

class SyncOpticalReceiving extends SyncState {
  /// One-time transfer code to show on this (receiving) device. The user types
  /// it on the sending device. Kept in memory only.
  final String transferCode;

  /// False while the code is shown; true once the camera is scanning.
  final bool scanning;
  final int solvedChunks;
  final int totalChunks;
  final double progress;
  final String? sessionHash;

  const SyncOpticalReceiving({
    required this.transferCode,
    required this.scanning,
    required this.solvedChunks,
    required this.totalChunks,
    required this.progress,
    this.sessionHash,
  });
}

class SyncProvider extends ChangeNotifier {
  final P2pSyncService _service = P2pSyncService();
  final EncryptionService _encryption = EncryptionService();

  SyncState _state = const SyncIdle();
  SyncState get state => _state;

  bool get isHosting => _state is SyncHosting;

  void _setState(SyncState state) {
    _state = state;
    notifyListeners();
  }

  // ─── Host ──────────────────────────────────────────────────────────────────

  /// Bind a listener on a random port and begin waiting for a peer. The payload
  /// is not sent on connect; once a client authenticates the host holds the
  /// connection open (state → [SyncHosting] with `clientConnected == true`) and
  /// the sender pushes data via [sendFullSync] / [sendSelectiveSync].
  Future<void> startHosting({required int idleTimeoutSeconds}) async {
    final code = P2pSyncService.generatePairingCode();
    try {
      final binding = await _service.startHost(
        code: code,
        idleTimeout: Duration(seconds: idleTimeoutSeconds),
        onClientConnected: _onClientConnected,
        onClientDisconnected: _onClientDisconnected,
        onError: (error) =>
            _setState(SyncError(SyncErrorCode.syncFailed, p2pCode: error.code)),
        onTimedOut: () => _setState(const SyncError(SyncErrorCode.hostTimeout)),
      );
      _setState(
        SyncHosting(
          ipAddress: binding.ipAddress,
          port: binding.port,
          code: code,
        ),
      );
    } catch (e) {
      AppLogger.error('Could not start hosting', e);
      _setState(const SyncError(SyncErrorCode.hostStartFailed));
    }
  }

  void _onClientConnected() {
    final current = _state;
    if (current is SyncHosting) {
      _setState(current.copyWith(clientConnected: true));
    }
  }

  void _onClientDisconnected() {
    final current = _state;
    if (current is SyncHosting && !current.sending) {
      _setState(current.copyWith(clientConnected: false));
    }
  }

  /// Full Sync to a fresh client: send all accounts and syncable settings
  /// ([AppConstants.syncModeFull] — settings overwrite on the client).
  Future<void> sendFullSync({
    required List<Account> accounts,
    required Map<String, dynamic> settingsSnapshot,
  }) => _send(
    accounts: accounts,
    settingsSnapshot: settingsSnapshot,
    includeAccounts: true,
    includeSettings: true,
    mode: AppConstants.syncModeFull,
  );

  /// Selective incremental sync: send only the chosen categories
  /// ([AppConstants.syncModeIncremental] — the client never overrides its own
  /// data and applies settings fill-only).
  Future<void> sendSelectiveSync({
    required List<Account> accounts,
    required Map<String, dynamic> settingsSnapshot,
    required bool includeAccounts,
    required bool includeSettings,
  }) => _send(
    accounts: accounts,
    settingsSnapshot: settingsSnapshot,
    includeAccounts: includeAccounts,
    includeSettings: includeSettings,
    mode: AppConstants.syncModeIncremental,
  );

  Future<void> _send({
    required List<Account> accounts,
    required Map<String, dynamic> settingsSnapshot,
    required bool includeAccounts,
    required bool includeSettings,
    required String mode,
  }) async {
    final current = _state;
    if (current is! SyncHosting || !current.clientConnected) {
      _setState(const SyncError(SyncErrorCode.noDeviceConnected));
      return;
    }
    if (!includeAccounts && !includeSettings) {
      _setState(const SyncError(SyncErrorCode.nothingSelected));
      return;
    }

    final items = <String>[
      if (includeAccounts) 'Accounts',
      if (includeSettings) 'Settings',
    ];
    _setState(current.copyWith(sending: true, sendingItems: items));

    try {
      final payload = await _buildPayload(
        accounts: includeAccounts ? accounts : const [],
        settingsSnapshot: includeSettings ? settingsSnapshot : null,
        includeAccounts: includeAccounts,
        mode: mode,
      );
      await _service.sendToConnectedClient(payload);
      _setState(
        SyncCompleted(
          SyncSummary(
            isHost: true,
            mode: mode,
            includedAccounts: includeAccounts,
            includedSettings: includeSettings,
            accounts: includeAccounts ? accounts.length : 0,
            settings: includeSettings ? settingsSnapshot.length : 0,
          ),
        ),
      );
    } on P2pSyncException catch (e) {
      AppLogger.error('Sync failed', e);
      _setState(SyncError(SyncErrorCode.syncFailed, p2pCode: e.code));
    } catch (e) {
      AppLogger.error('Sync failed', e);
      _setState(const SyncError(SyncErrorCode.syncFailed));
    }
  }

  /// Build the plaintext JSON payload: device-key-decrypted secrets in the same
  /// shape as an encrypted backup, plus an optional settings object and a sync
  /// mode marker. Plaintext exists only transiently and is never logged.
  Future<String> _buildPayload({
    required List<Account> accounts,
    required Map<String, dynamic>? settingsSnapshot,
    required bool includeAccounts,
    required String mode,
  }) async {
    final backup = <String, dynamic>{
      'version': AppConstants.backupVersion,
      'created': DateTime.now().toIso8601String(),
      AppConstants.syncPayloadKeySyncMode: mode,
    };

    if (includeAccounts) {
      final decryptedAccounts = await Future.wait(
        accounts.map((account) async {
          final secret = await _encryption.decrypt(account.secret);
          return account.copyWith(secret: secret);
        }),
      );
      backup['accounts'] = decryptedAccounts.map((a) => a.toMap()).toList();
    }

    if (settingsSnapshot != null) {
      backup[AppConstants.syncPayloadKeySettings] = settingsSnapshot;
    }

    return jsonEncode(backup);
  }

  Future<void> stopHosting() async {
    await _service.stopHost();
    _setState(const SyncIdle());
  }

  // ─── Client ────────────────────────────────────────────────────────────────

  /// Connect to a host, wait for the sender to choose, then import the received
  /// payload. [importData] routes accounts through the account import funnel
  /// (client-wins) and [applySettings] applies any synced settings.
  Future<void> joinSync({
    required String hostIp,
    required int port,
    required String code,
    required Future<ImportResult> Function(Map<String, dynamic> data)
    importData,
    required Future<int> Function(
      Map<String, dynamic> settings, {
      required bool overwrite,
    })
    applySettings,
  }) async {
    _setState(const SyncConnecting());
    try {
      final normalized = P2pSyncService.normalizeCode(code);
      final plain = await _service.connectAndFetch(
        hostIp: hostIp.trim(),
        port: port,
        code: normalized,
        onConnected: () => _setState(const SyncWaitingForSender()),
      );

      _setState(const SyncSyncing());
      final data = P2pSyncService.validateAndParse(plain);

      final importResult = await importData(data);

      final mode =
          (data[AppConstants.syncPayloadKeySyncMode] as String?) ??
          AppConstants.syncModeIncremental;
      final settings =
          data[AppConstants.syncPayloadKeySettings] as Map<String, dynamic>?;
      var settingsApplied = 0;
      if (settings != null && settings.isNotEmpty) {
        settingsApplied = await applySettings(
          settings,
          overwrite: mode == AppConstants.syncModeFull,
        );
      }

      _setState(
        SyncCompleted(
          SyncSummary(
            isHost: false,
            mode: mode,
            includedAccounts: data.containsKey('accounts'),
            includedSettings: settings != null,
            accounts: importResult.accountsAdded,
            settings: settingsApplied,
            accountsSkipped: importResult.accountsSkipped,
          ),
        ),
      );
    } on P2pSyncException catch (e) {
      AppLogger.error('Sync failed', e);
      _setState(SyncError(SyncErrorCode.syncFailed, p2pCode: e.code));
    } catch (e) {
      AppLogger.error('Sync failed', e);
      _setState(const SyncError(SyncErrorCode.syncFailed));
    }
  }

  // ─── Optical Air-Gap Sync ──────────────────────────────────────────────────

  OpticalSyncEncoder? _opticalEncoder;
  OpticalSyncDecoder? _opticalDecoder;
  String? _opticalTransferCode;
  Timer? _opticalStreamTimer;

  /// Start animated QR video stream transmission at target [fps] (10-15 FPS).
  /// [transferCode] is the code typed from the receiving device; the payload is
  /// sealed with it, so the QR frames carry only ciphertext.
  Future<void> startOpticalTransmitting({
    required List<Account> accounts,
    required Map<String, dynamic> settingsSnapshot,
    required String transferCode,
    int fps = 12,
  }) async {
    await reset();
    final code = OpticalSyncCrypto.parseTransferCode(transferCode);
    if (code == null) {
      _setState(const SyncError(SyncErrorCode.opticalCodeInvalid));
      return;
    }
    // State stays SyncIdle (a plain spinner) while the payload is sealed.
    try {
      final jsonPayload = await _buildPayload(
        accounts: accounts,
        settingsSnapshot: settingsSnapshot,
        includeAccounts: true,
        mode: AppConstants.syncModeFull,
      );

      // PBKDF2 is slow on purpose; keep it off the UI isolate.
      final sealed = await Isolate.run(
        () => OpticalSyncCrypto.seal(jsonPayload, code),
      );
      final encoder = OpticalSyncEncoder(sealed);
      _opticalEncoder = encoder;

      var frameIndex = 0;
      final initialFrame = encoder.getFrame(frameIndex);

      _setState(
        SyncOpticalTransmitting(
          sessionHash: encoder.sessionHash,
          totalChunks: encoder.totalChunks,
          currentFrameIndex: frameIndex,
          fps: fps,
          currentQrData: initialFrame.toJsonString(),
        ),
      );

      _startOpticalTimer(fps);
    } catch (e) {
      AppLogger.error('Failed to start optical stream', e);
      _setState(const SyncError(SyncErrorCode.opticalStartFailed));
    }
  }

  void _startOpticalTimer(int fps) {
    _opticalStreamTimer?.cancel();
    final intervalMs = (1000 / fps).round();
    _opticalStreamTimer = Timer.periodic(Duration(milliseconds: intervalMs), (
      _,
    ) {
      final current = _state;
      final encoder = _opticalEncoder;
      if (current is SyncOpticalTransmitting && encoder != null) {
        final nextIdx = current.currentFrameIndex + 1;
        final frame = encoder.getFrame(nextIdx);
        _setState(
          current.copyWith(
            currentFrameIndex: nextIdx,
            currentQrData: frame.toJsonString(),
          ),
        );
      }
    });
  }

  void setOpticalFps(int fps) {
    final current = _state;
    if (current is SyncOpticalTransmitting) {
      _setState(current.copyWith(fps: fps));
      _startOpticalTimer(fps);
    }
  }

  /// Initialize Optical Receiver state with a new one-time transfer code. The
  /// screen shows the code until [beginOpticalScanning] is called.
  Future<void> startOpticalReceiving() async {
    // Wait for reset: it ends by setting SyncIdle, which must not overwrite
    // the receiving state set below.
    await reset();
    final code = OpticalSyncCrypto.generateTransferCode();
    _opticalTransferCode = code;
    _opticalDecoder = OpticalSyncDecoder();
    _setState(
      SyncOpticalReceiving(
        transferCode: code,
        scanning: false,
        solvedChunks: 0,
        totalChunks: 0,
        progress: 0.0,
      ),
    );
  }

  /// The user has typed the code on the sender; start reading frames.
  void beginOpticalScanning() {
    final current = _state;
    if (current is SyncOpticalReceiving && !current.scanning) {
      _setState(
        SyncOpticalReceiving(
          transferCode: current.transferCode,
          scanning: true,
          solvedChunks: current.solvedChunks,
          totalChunks: current.totalChunks,
          progress: current.progress,
          sessionHash: current.sessionHash,
        ),
      );
    }
  }

  /// Ingest raw frame string scanned from transmitter QR stream.
  Future<void> processOpticalFrame({
    required String rawFrame,
    required Future<ImportResult> Function(Map<String, dynamic> data)
    importData,
    required Future<int> Function(
      Map<String, dynamic> settings, {
      required bool overwrite,
    })
    applySettings,
  }) async {
    final decoder = _opticalDecoder;
    final code = _opticalTransferCode;
    if (decoder == null || code == null || decoder.isComplete) return;
    final current = _state;
    if (current is! SyncOpticalReceiving || !current.scanning) return;

    final progressMade = decoder.processFrameString(rawFrame);
    if (progressMade) {
      _setState(
        SyncOpticalReceiving(
          transferCode: code,
          scanning: true,
          solvedChunks: decoder.solvedCount,
          totalChunks: decoder.totalChunks,
          progress: decoder.progress,
          sessionHash: decoder.sessionHash,
        ),
      );
    }

    if (decoder.isComplete) {
      _setState(const SyncSyncing());
      try {
        final sealed = decoder.getReconstructedSealed();
        // PBKDF2 is slow on purpose; keep it off the UI isolate.
        final reconstructedJson = await Isolate.run(
          () => OpticalSyncCrypto.open(sealed, code),
        );
        final data = P2pSyncService.validateAndParse(reconstructedJson);

        final importResult = await importData(data);
        final mode =
            (data[AppConstants.syncPayloadKeySyncMode] as String?) ??
            AppConstants.syncModeFull;
        final settings =
            data[AppConstants.syncPayloadKeySettings] as Map<String, dynamic>?;
        var settingsApplied = 0;
        if (settings != null && settings.isNotEmpty) {
          settingsApplied = await applySettings(
            settings,
            overwrite: mode == AppConstants.syncModeFull,
          );
        }

        _setState(
          SyncCompleted(
            SyncSummary(
              isHost: false,
              mode: mode,
              includedAccounts: data.containsKey('accounts'),
              includedSettings: settings != null,
              accounts: importResult.accountsAdded,
              settings: settingsApplied,
              accountsSkipped: importResult.accountsSkipped,
            ),
          ),
        );
      } on OpticalSyncException catch (e) {
        AppLogger.error('Optical sync decoding failed', e);
        _setState(
          SyncError(SyncErrorCode.opticalDecodeFailed, opticalCode: e.code),
        );
      } catch (e) {
        AppLogger.error('Optical sync decoding failed', e);
        _setState(const SyncError(SyncErrorCode.opticalDecodeFailed));
      }
    }
  }

  /// Return to the idle state (e.g. to retry after an error or completion).
  Future<void> reset() async {
    _opticalStreamTimer?.cancel();
    _opticalStreamTimer = null;
    _opticalEncoder = null;
    _opticalDecoder = null;
    _opticalTransferCode = null;
    await _service.stopHost();
    _setState(const SyncIdle());
  }
}
