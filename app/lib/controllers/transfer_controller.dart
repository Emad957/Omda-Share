import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../core/app_strings.dart';
import '../core/app_theme.dart';
import '../core/constants.dart';
import '../core/crypto_utils.dart';
import '../core/logger.dart';
import '../domain/models/device_info.dart';
import '../domain/models/file_manifest.dart';
import '../domain/models/file_metadata.dart';
import '../domain/models/protocol_packet.dart';
import '../domain/models/reverse_connect_signal.dart';
import '../domain/transports/transfer_transport.dart';
import '../domain/models/transfer_session.dart';
import '../engine/transfer_manager.dart';
import '../main.dart';
import '../services/device_info_service.dart';
import '../services/history_service.dart';
import '../services/notification_service.dart';
import '../services/permission_service.dart';
import '../services/settings_service.dart';
import '../services/storage_service.dart';
import '../services/system_share_service.dart';
import '../services/windows_hotspot_service.dart';
import '../transports/lan/hotspot_connector.dart';
import '../transports/lan/lan_discovery_service.dart';
import '../transports/lan/lan_transport.dart';
import '../domain/models/wifi_band_info.dart';
import '../transports/lan/network_interface_helper.dart';
import '../ui/dialogs/inbound_approval_dialog.dart';
import '../ui/screens/paired_session_screen.dart';
import '../ui/widgets/app_ui.dart';
import '../ui/screens/preparations_screen.dart';
import '../ui/screens/receive_qr_screen.dart';
import '../ui/screens/send_picker_screen.dart';
import '../ui/screens/transfer_screen.dart';

class PairingResult {
  final bool success;
  final String message;
  final int? latencyMs;

  PairingResult({
    required this.success,
    required this.message,
    this.latencyMs,
  });
}

class PortTestResult {
  final int port;
  final String service;
  final bool reachable;
  final int? latencyMs;
  final String? error;

  PortTestResult({
    required this.port,
    required this.service,
    required this.reachable,
    this.latencyMs,
    this.error,
  });
}

class TransferController extends ChangeNotifier {
  final DeviceInfoService deviceInfoService = DeviceInfoService();
  final StorageService storageService = StorageService();
  final HistoryService historyService = HistoryService();
  final SettingsService settingsService;

  late final LanDiscoveryService _discoveryService;
  late final LanTransport _lanTransport;
  TransferManager? _transferManager;

  DeviceInfo? _myDevice;
  List<DeviceInfo> _discoveredPeers = [];
  final List<FileMetadata> _selectedFiles = [];
  TransferSession? _activeSession;
  WifiBandInfo? _wifiBandInfo;

  StreamSubscription? _peersSub;
  StreamSubscription? _sessionSub;
  StreamSubscription? _reverseConnectSub;
  Timer? _bandRefreshTimer;

  // Inbound approval request future completer
  Completer<bool>? _pendingApprovalCompleter;
  FileManifest? _pendingManifest;
  int? _pendingAvailableBytes;
  DeviceInfo? _pendingRequestFrom;
  bool _requestPromptOpen = false;

  DeviceInfo? _pairedPeer;
  String? _pairSessionId;
  bool _pairedViaDirect5Ghz = false;
  bool _pairApprovalOpen = false;
  final Set<String> _terminalRecordedSessions = {};
  final Set<String> _bandRefreshedSessions = {};
  final Set<String> _dismissedSessionIds = {};
  final Set<String> _unsupportedFiveGhzPeers = {};
  Timer? _queuedDispatchTimer;

  static const int _maxTrackedSessionIds = 200;

  bool _rememberSession(Set<String> set, String sessionId) {
    final added = set.add(sessionId);
    while (set.length > _maxTrackedSessionIds) {
      set.remove(set.first);
    }
    return added;
  }

  DeviceInfo? get pairedPeer => _pairedPeer;
  bool get isInPairedSession => _pairedPeer != null;
  bool get pairedViaDirect5Ghz => _pairedViaDirect5Ghz;

  int? get pendingAvailableBytes => _pendingAvailableBytes;
  bool get hasInsufficientDiskSpace {
    final avail = _pendingAvailableBytes;
    final needed = _pendingManifest?.totalBytes ?? 0;
    return avail != null && needed > 0 && avail < needed;
  }

  /// A device that scanned our QR and is waiting for us to pick files.
  DeviceInfo? get pendingRequestFrom => _pendingRequestFrom;

  void clearPendingRequest() {
    if (_pendingRequestFrom == null) return;
    _pendingRequestFrom = null;
    notifyListeners();
  }

  void _handleTransferRequest(DeviceInfo requester) {
    _pendingRequestFrom = requester;
    notifyListeners();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ctx = rootNavigatorKey.currentContext;
      // If the user already selected files on this device, start sending immediately!
      if (_selectedFiles.isNotEmpty) {
        AppLogger.info('Requester ${requester.name} scanned our QR while ${_selectedFiles.length} files selected. Auto-starting transfer!');
        if (ctx != null) {
          // Dismiss open QR dialog or sheets if active
          Navigator.of(ctx).popUntil((route) => route is! PopupRoute);
          Navigator.of(ctx).push(
            MaterialPageRoute(
              builder: (_) => TransferScreen(controller: this),
            ),
          );
        }
        await sendToDevice(requester);
        return;
      }

      _promptSendToRequester(requester);
    });
  }

  Future<void> _promptSendToRequester(DeviceInfo requester) async {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null || _requestPromptOpen) return;
    _requestPromptOpen = true;

    final s = AppStrings.fromLocale(
      settingsService.locale ??
          WidgetsBinding.instance.platformDispatcher.locale,
    );

    bool accepted = false;
    try {
      accepted = await showDialog<bool>(
            context: ctx,
            builder: (dialogCtx) => AlertDialog(
              title: Text(
                s.peerAskedForFiles(requester.name),
                style: const TextStyle(fontSize: 17),
              ),
              content: Text(
                s.pickFilesPrompt,
                style: const TextStyle(fontSize: 14),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx, false),
                  child: Text(s.ignore),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(dialogCtx, true),
                  child: Text(s.pickFiles),
                ),
              ],
            ),
          ) ??
          false;
    } finally {
      _requestPromptOpen = false;
      clearPendingRequest();
    }

    if (!accepted) return;
    rootNavigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => SendPickerScreen(
          controller: this,
          preSelectedPeer: requester,
        ),
      ),
    );
  }

  /// Asks [peer] (the device that showed its QR) to send us files.
  ///
  /// The other side gets a prompt to pick files; the actual transfer then runs
  /// in the normal direction, so nothing about the protocol changes.
  ///
  /// [localIp] overrides the address we advertise back — when we joined a
  /// Wi-Fi Direct group we must hand out the group IP (192.168.49.x), not our
  /// normal LAN address, or the sender cannot reach us.
  Future<bool> requestTransferFrom(DeviceInfo peer, {String? localIp}) async {
    TransportConnection? conn;
    try {
      conn = await _lanTransport.connect(targetDevice: peer);
      final deviceJson = myDevice?.toJson() ?? <String, dynamic>{};
      if (localIp != null && localIp.isNotEmpty) {
        deviceJson['ipAddresses'] = <String>[localIp];
      }
      final packet = ProtocolPacket.fromJson(PacketType.transferRequest, {
        'device': deviceJson,
      });
      await conn.sendData(packet.toBytes());
      await conn.flush();
      AppLogger.info('Sent transfer request to ${peer.name}');
      return true;
    } catch (e) {
      AppLogger.warning('Could not send transfer request to ${peer.name}: $e');
      return false;
    } finally {
      try {
        await conn?.close();
      } catch (_) {}
    }
  }

  TransferController({required this.settingsService}) {
    _discoveryService = LanDiscoveryService();
    _lanTransport = LanTransport();
  }

  DeviceInfo? get myDevice => _myDevice;
  List<DeviceInfo> get discoveredPeers => _discoveredPeers;
  List<FileMetadata> get selectedFiles => List.unmodifiable(_selectedFiles);
  TransferSession? get activeSession => _activeSession;
  FileManifest? get pendingManifest => _pendingManifest;
  bool get hasPendingApproval => _pendingApprovalCompleter != null;
  WifiBandInfo? get wifiBandInfo => _wifiBandInfo;
  bool get is24GhzWarning => _wifiBandInfo != null && !_wifiBandInfo!.is5Ghz && _wifiBandInfo!.band == '2.4GHz';

  final List<({DeviceInfo? target, List<FileMetadata> files})> _queuedTransfers = [];
  List<FileMetadata> get queuedFiles =>
      List.unmodifiable(_queuedTransfers.expand((e) => e.files));

  void queueFilesForActivePeer(
    List<FileMetadata> files, {
    DeviceInfo? targetDevice,
  }) {
    if (files.isEmpty) return;
    _queuedTransfers.add((
      target: targetDevice,
      files: List<FileMetadata>.from(files),
    ));
    notifyListeners();
  }

  void clearQueuedFiles() {
    _queuedDispatchTimer?.cancel();
    _queuedDispatchTimer = null;
    _queuedTransfers.clear();
    notifyListeners();
  }

  int get totalSelectedBytes => _selectedFiles.fold(0, (sum, f) => sum + f.size);

  Future<void> initialize() async {
    try {
      // Request permissions on Android
      await PermissionService.requestRequiredPermissions();

      _myDevice = await deviceInfoService.getLocalDeviceInfo();
      await refreshPhysicalLinkInfo();
      if (settingsService.saveDirectory != null &&
          settingsService.saveDirectory!.isNotEmpty) {
        storageService.setCustomSaveDirectory(settingsService.saveDirectory!);
      }
      final saveDir = await storageService.getSaveDirectory();

      _transferManager = TransferManager(
        transport: _lanTransport,
        myDevice: _myDevice!,
        saveDirectory: saveDir,
        trustedDeviceIds: settingsService.trustedDeviceIds,
        autoAcceptTrusted: settingsService.autoAcceptTrusted,
        onApprovalRequired: _handleInboundApprovalPrompt,
        onTransferRequested: _handleTransferRequest,
        onUpgrade5GhzRequested: _handleUpgrade5GhzRequest,
        onClipboardTextReceived: _handleIncomingClipboardText,
        onPairRoomRequested: _handlePairRoomRequested,
        onPairRoomEstablished: _handlePairRoomEstablished,
        onPairRoomDisconnected: _handlePairRoomDisconnected,
        onOpenReceiveQrRequested: _handleOpenReceiveQrRequested,
        onPeerDiscovered: (peer) => _discoveryService.registerExternalPeer(peer),
        onSendReverseSignal: (signal, {targetIps}) => _discoveryService.sendReverseConnectSignal(signal, targetIps: targetIps),
      );
      _discoveryService.isPeerStandbyConnected =
          (id) => _transferManager?.hasStandbyConnection(id) ?? false;

      _sessionSub = _transferManager!.sessionStream.listen((session) {
        final isDismissed = _dismissedSessionIds.contains(session.sessionId);
        if (!isDismissed) {
          _activeSession = session;
        }
        final s = AppStrings.fromLocale(
          settingsService.locale ??
              WidgetsBinding.instance.platformDispatcher.locale,
        );

        // Manage Android Foreground Service during transfers
        if (session.status == TransferStatus.transferring) {
          if (isDismissed) return;
          // If an inbound transfer actually arrived over the home Wi-Fi LAN
          // instead of the P2P/Hotspot subnet, tear down the unused P2P group
          // immediately so the Wi-Fi radio stops time-slicing between channels.
          // Never tear down an active paired 5 GHz room's P2P group because a
          // 3rd LAN peer initiated an inbound transfer.
          if (_rememberSession(_bandRefreshedSessions, session.sessionId)) {
            unawaited(refreshPhysicalLinkInfo().catchError((_) {}));
            Future.delayed(const Duration(milliseconds: 1500), () {
              if (_activeSession?.sessionId == session.sessionId &&
                  _wifiBandInfo?.is5Ghz != true) {
                unawaited(refreshPhysicalLinkInfo().catchError((_) {}));
              }
            });
          }
        } else if (session.status == TransferStatus.completed) {
          if (_rememberSession(_terminalRecordedSessions, session.sessionId)) {
            _recordHistory(session);
            if (!isDismissed) {
              _checkAndDispatchQueuedFiles(session.peerDevice);
            }

            // Native Windows / Desktop notification on completion
            final openFolder = session.fileLocalPaths.values.firstOrNull != null
                ? File(session.fileLocalPaths.values.first).parent.path
                : settingsService.saveDirectory;

            NotificationService.showTransferComplete(
              peerName: session.peerDevice.name,
              fileCount: session.totalFiles,
              totalBytes: session.totalBytes,
              isSender: session.isSender,
              openFolderPath: openFolder,
              strings: s,
            );
          }
        } else if (session.status == TransferStatus.failed) {
          if (_rememberSession(_terminalRecordedSessions, session.sessionId)) {
            _recordHistory(session);

            // Native Windows / Desktop notification on failure
            NotificationService.showTransferFailed(
              peerName: session.peerDevice.name,
              errorMessage: session.errorMessage ?? s.connectionLost,
              isSender: session.isSender,
              strings: s,
            );
          }
        } else if (session.status == TransferStatus.cancelled) {
          if (_rememberSession(_terminalRecordedSessions, session.sessionId)) {
            _recordHistory(session);
          }
        }

        if (!isDismissed) {
          notifyListeners();
        }
      });

      await _transferManager!.startListening();

      // Start Discovery and Beacons
      _peersSub = _discoveryService.discoveredDevicesStream.listen((peers) {
        _discoveredPeers = peers;
        for (final p in peers) {
          _proactiveStandbyConnect(p);
        }
        notifyListeners();
      });

      // Listen for incoming reverse connection requests (VPN/Proxy bypass)
      _reverseConnectSub = _discoveryService.reverseConnectStream.listen((signal) {
        _transferManager?.handleReverseConnectSignal(signal);
      });

      await _discoveryService.startDiscovery();
      await _discoveryService.startAdvertising(_myDevice!);

      _bandRefreshTimer?.cancel();
      _bandRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        final status = _activeSession?.status;
        if (status == TransferStatus.transferring ||
            status == TransferStatus.connecting) {
          return;
        }
        unawaited(refreshPhysicalLinkInfo().catchError((_) {}));
      });

      AppLogger.info('TransferController initialized for device: ${_myDevice!.name}');
      notifyListeners();
    } catch (e, st) {
      AppLogger.error('Failed to initialize TransferController', e, st);
    }
  }

  Future<bool> _handleInboundApprovalPrompt(FileManifest manifest) async {
    AppLogger.info('Inbound approval required for manifest from ${manifest.senderDevice.name} (PIN: ${manifest.pairingCode})');
    if (rootNavigatorKey.currentContext == null) {
      AppLogger.warning('No active UI context to show InboundApprovalDialog; rejecting');
      return false;
    }

    final displaced = _pendingApprovalCompleter;
    if (displaced != null && !displaced.isCompleted) {
      displaced.complete(false);
    }

    final completer = Completer<bool>();
    _pendingManifest = manifest;
    _pendingAvailableBytes = null;
    _pendingApprovalCompleter = completer;
    try {
      final saveDir = await storageService.getSaveDirectory();
      if (identical(_pendingApprovalCompleter, completer)) {
        _pendingAvailableBytes = await SystemShareService.getAvailableStorageBytes(saveDir);
      }
    } catch (_) {}
    if (!identical(_pendingApprovalCompleter, completer) || completer.isCompleted) {
      return false;
    }
    notifyListeners();

    // Automatically surface dialog over whatever screen is currently active
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!identical(_pendingApprovalCompleter, completer) || completer.isCompleted) {
        return;
      }
      final context = rootNavigatorKey.currentContext;
      if (context == null) {
        rejectPendingTransfer();
        return;
      }
      InboundApprovalDialog.show(context, this, manifest).whenComplete(() {
        if (identical(_pendingApprovalCompleter, completer) && !completer.isCompleted) {
          rejectPendingTransfer();
        }
      });
    });

    return completer.future;
  }

  void approvePendingTransfer({bool alwaysTrust = false}) {
    final manifest = _pendingManifest;
    final completer = _pendingApprovalCompleter;
    if (manifest != null && alwaysTrust) {
      settingsService.addTrustedDevice(manifest.senderDevice.id);
    }
    AppLogger.info('Transfer approved by user');
    _pendingApprovalCompleter = null;
    _pendingManifest = null;
    _pendingAvailableBytes = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(true);
    }
    notifyListeners();
  }

  void rejectPendingTransfer() {
    AppLogger.info('Transfer rejected by user');
    final completer = _pendingApprovalCompleter;
    _pendingApprovalCompleter = null;
    _pendingManifest = null;
    _pendingAvailableBytes = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(false);
    }
    notifyListeners();
  }

  bool get _hasLiveActiveSession {
    final active = _activeSession;
    return active != null &&
        (active.status == TransferStatus.connecting ||
            active.status == TransferStatus.waitingApproval ||
            active.status == TransferStatus.transferring ||
            active.status == TransferStatus.paused);
  }

  Future<bool> sendClipboardText(DeviceInfo targetDevice, String text) async {
    if (_transferManager == null) return false;
    return await _transferManager!.sendClipboardText(
      targetDevice: targetDevice,
      text: text,
    );
  }

  void _handleIncomingClipboardText(DeviceInfo sender, String text) {
    final cleanText = text.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'),
      '',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null) return;
      final s = AppStrings.fromLocale(
        settingsService.locale ??
            WidgetsBinding.instance.platformDispatcher.locale,
      );
      showDialog(
        context: ctx,
        builder: (dialogCtx) => AlertDialog(
          title: Text(
            s.textFromPeer(sender.name),
            style: const TextStyle(fontSize: 17),
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: (MediaQuery.sizeOf(dialogCtx).height * 0.55)
                  .clamp(160.0, 340.0),
            ),
            child: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: SelectableText(
                  cleanText,
                  style: const TextStyle(fontSize: 13.5, height: 1.45),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text(s.close),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: Text(s.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: cleanText));
                if (dialogCtx.mounted) {
                  Navigator.pop(dialogCtx);
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(
                      content: Text(s.copiedToClipboard),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      );
    });
  }

  // =========================================================================
  // PAIRING & CONNECTION TESTING
  // =========================================================================

  /// Proactively tests reachability & exchanges a ping/pong probe with peer
  Future<PairingResult> pairWithDevice(DeviceInfo peer) async {
    final ip = peer.ipAddresses.isNotEmpty ? peer.ipAddresses.first : '127.0.0.1';
    final port = peer.port;
    AppLogger.info('Pairing probe initiating to ${peer.name} at $ip:$port...');

    final sw = Stopwatch()..start();
    Socket? socket;
    StreamSubscription<Uint8List>? sub;
    try {
      final pingSessionId = 'ping_${DateTime.now().millisecondsSinceEpoch}';
      socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 4));

      final pongCompleter = Completer<bool>();
      final decoder = PacketStreamDecoder();
      sub = socket.listen(
        (data) {
          for (final pkt in decoder.feed(data)) {
            if (pkt.type == PacketType.handshakeResponse) {
              try {
                final json = pkt.asJson;
                if (json['isPong'] == true &&
                    (json['sessionId'] == null ||
                        json['sessionId'] == pingSessionId)) {
                  if (!pongCompleter.isCompleted) pongCompleter.complete(true);
                }
              } catch (_) {}
            }
          }
        },
        onError: (_) {
          if (!pongCompleter.isCompleted) pongCompleter.complete(false);
        },
        onDone: () {
          if (!pongCompleter.isCompleted) pongCompleter.complete(false);
        },
      );

      final pingPacket = ProtocolPacket.fromJson(PacketType.handshakeRequest, {
        'sessionId': pingSessionId,
        'senderDevice': myDevice?.toJson(),
        'isPing': true,
      });

      socket.add(pingPacket.toBytes());
      await socket.flush();

      final gotPong = await pongCompleter.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () => false,
      );
      sw.stop();
      final latencyMs = sw.elapsedMilliseconds;

      if (!gotPong) {
        throw TimeoutException('No pong response received from $ip:$port');
      }

      AppLogger.info('Pairing probe successful with ${peer.name} ($ip:$port, ${latencyMs}ms)');
      return PairingResult(
        success: true,
        message: 'Paired successfully with ${peer.name}!\nTCP port $port is OPEN & reachable (${latencyMs}ms).',
        latencyMs: latencyMs,
      );
    } catch (e) {
      sw.stop();
      AppLogger.warning('Direct pairing probe failed to ${peer.name} at $ip:$port: $e. Probing Reverse Channel (VPN/Proxy bypass)...');
      await sub?.cancel();
      sub = null;
      try { socket?.destroy(); } catch (_) {}
      socket = null;

      if (_myDevice != null && _transferManager != null) {
        try {
          final pingSessionId = 'ping_rev_${DateTime.now().millisecondsSinceEpoch}';
          final revSw = Stopwatch()..start();
          final pongFuture = _transferManager!.waitForPingPong(
            pingSessionId,
            timeout: const Duration(seconds: 4),
          );
          final myIps = await NetworkInterfaceHelper.getLocalIPv4Addresses();
          final sig = ReverseConnectSignal(
            targetDeviceId: peer.id,
            sessionId: pingSessionId,
            senderDevice: _myDevice!,
            senderIps: myIps,
            senderPort: _transferManager?.boundPort ?? AppConstants.defaultTransferPort,
            isPing: true,
          );
          await _discoveryService.sendReverseConnectSignal(sig, targetIps: peer.ipAddresses);
          final gotReversePong = await pongFuture;
          revSw.stop();

          if (gotReversePong) {
            return PairingResult(
              success: true,
              message: 'Paired with ${peer.name} via Reverse LAN Channel!\n\nDirect inbound port $port was blocked on ${peer.name} (due to active VPN/Proxy or device firewall).\nOmdaShare will automatically transfer files over the Reverse Channel without issues.',
              latencyMs: revSw.elapsedMilliseconds,
            );
          }
        } catch (_) {}
      }

      return PairingResult(
        success: false,
        message: 'Could not connect to $ip:$port ($e).\n\nPossible reasons:\n1. Windows Defender Firewall blocking port $port on the target PC.\n2. Wi-Fi router has AP/Client isolation enabled.\n3. Target device is sleeping or app is in background.',
      );
    } finally {
      await sub?.cancel();
      try { await socket?.close(); } catch (_) { socket?.destroy(); }
    }
  }

  /// Tests TCP reachability for both transfer port (53318) and web share port (53319)
  Future<Map<int, PortTestResult>> testPeerPorts(String targetIp) async {
    AppLogger.info('Testing ports 53318 and 53319 on $targetIp...');
    final results = <int, PortTestResult>{};

    // Test 53318 (TCP Transfer)
    final sw1 = Stopwatch()..start();
    Socket? tcpSocket;
    try {
      tcpSocket = await Socket.connect(targetIp, AppConstants.defaultTransferPort, timeout: const Duration(seconds: 4));
      sw1.stop();
      results[AppConstants.defaultTransferPort] = PortTestResult(
        port: AppConstants.defaultTransferPort,
        service: 'TCP Transfer Port',
        reachable: true,
        latencyMs: sw1.elapsedMilliseconds,
      );
    } catch (e) {
      sw1.stop();
      results[AppConstants.defaultTransferPort] = PortTestResult(
        port: AppConstants.defaultTransferPort,
        service: 'TCP Transfer Port',
        reachable: false,
        error: e.toString(),
      );
    } finally {
      try { await tcpSocket?.close(); } catch (_) { tcpSocket?.destroy(); }
    }

    // Test 53319 (Web Share HTTP)
    final sw2 = Stopwatch()..start();
    HttpClient? client;
    try {
      client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 4)
        ..findProxy = (uri) => 'DIRECT';
      final req = await client.getUrl(Uri.parse('http://$targetIp:${AppConstants.defaultWebSharePort}/ping'));
      final resp = await req.close();
      sw2.stop();
      final statusCode = resp.statusCode;
      await resp.drain<void>();

      results[AppConstants.defaultWebSharePort] = PortTestResult(
        port: AppConstants.defaultWebSharePort,
        service: 'Web Share HTTP Port',
        reachable: statusCode == 200,
        latencyMs: sw2.elapsedMilliseconds,
      );
    } catch (e) {
      sw2.stop();
      results[AppConstants.defaultWebSharePort] = PortTestResult(
        port: AppConstants.defaultWebSharePort,
        service: 'Web Share HTTP Port',
        reachable: false,
        error: e.toString(),
      );
    } finally {
      client?.close(force: true);
    }

    AppLogger.info('Port test results for $targetIp: 53318=${results[53318]?.reachable}, 53319=${results[53319]?.reachable}');
    return results;
  }

  /// Refreshes connected Wi-Fi / LAN interface link speed and band
  Future<void> refreshPhysicalLinkInfo() async {
    if (Platform.isWindows) {
      final winWifi = await WindowsHotspotService.getWifiStatus();
      if (winWifi.hasAdapter && winWifi.isConnected) {
        _wifiBandInfo = WifiBandInfo(
          frequencyMhz: winWifi.is5Ghz ? 5180 : 2412,
          band: winWifi.is5Ghz ? '5GHz' : '2.4GHz',
          is5Ghz: winWifi.is5Ghz,
          supports5Ghz: winWifi.supports5Ghz,
        );
      } else {
        final linkMap = await NetworkInterfaceHelper.getPhysicalLinkInfo();
        _wifiBandInfo = WifiBandInfo(
          frequencyMhz: 0,
          band: linkMap['band'] as String? ?? 'Unknown',
          is5Ghz: linkMap['is5Ghz'] as bool? ?? false,
          supports5Ghz: winWifi.supports5Ghz,
          linkSpeedMbps: linkMap['linkSpeedMbps'] as int? ?? -1,
        );
      }
    } else {
      final linkMap = await NetworkInterfaceHelper.getPhysicalLinkInfo();
      _wifiBandInfo = WifiBandInfo(
        frequencyMhz: 0,
        band: linkMap['band'] as String? ?? 'Unknown',
        is5Ghz: linkMap['is5Ghz'] as bool? ?? false,
        linkSpeedMbps: linkMap['linkSpeedMbps'] as int? ?? -1,
      );
    }
    if (_wifiBandInfo != null && _myDevice != null) {
      _myDevice = _myDevice!.copyWith(
        supports5Ghz: _wifiBandInfo!.supports5Ghz,
        wifiBand: _normalizeBand(_wifiBandInfo!.band),
      );
      _transferManager?.myDevice = _myDevice!;
      _discoveryService.updateLocalDevice(_myDevice!);
    }
    notifyListeners();
  }

  /// Persists and immediately broadcasts an updated local device name.
  Future<void> updateDeviceName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await deviceInfoService.updateCustomName(trimmed);
    if (_myDevice != null) {
      _myDevice = _myDevice!.copyWith(name: trimmed);
    } else {
      _myDevice = await deviceInfoService.getLocalDeviceInfo();
    }
    _transferManager?.myDevice = _myDevice!;
    _discoveryService.updateLocalDevice(_myDevice!);
    notifyListeners();
  }

  static String _normalizeBand(String band) {
    final compact = band.replaceAll(' ', '').toLowerCase();
    if (compact == '2.4ghz') return '2.4GHz';
    if (compact == '5ghz') return '5GHz';
    if (compact == '6ghz') return '6GHz';
    if (compact == 'wired') return 'Wired';
    return 'unknown';
  }

  /// Runs a pure raw TCP link speed test (10s continuous memory transfer, no disk/crypto)
  Future<double> runLinkSpeedTest(DeviceInfo target) async {
    if (_transferManager == null) throw StateError('Transfer manager not ready');
    final speed = await _transferManager!.runLinkSpeedTest(targetDevice: target, durationSeconds: 10);
    return speed;
  }

  // =========================================================================
  // FILE PICKING
  // =========================================================================

  Future<void> pickFiles({
    FileType type = FileType.any,
    List<String>? allowedExtensions,
  }) async {
    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: type,
        allowedExtensions: allowedExtensions,
      );

      if (pickedFiles.isNotEmpty) {
        for (final pf in pickedFiles) {
          final path = pf.path;
          if (path != null) {
            final file = File(path);
            if (await file.exists()) {
              final size = await file.length();
              final name = pf.name;
              final meta = FileMetadata(
                id: 'file_${_selectedFiles.length}_${DateTime.now().millisecondsSinceEpoch}',
                name: name,
                size: size,
                localAbsolutePath: path,
              );
              _selectedFiles.add(meta);
              AppLogger.info('Picked file: $name ($size bytes) from $path');
            }
          }
        }
        _rebuildSelectedPathSet();
        notifyListeners();
      }
    } catch (e, st) {
      AppLogger.error('Failed to pick files', e, st);
    }
  }

  Future<void> pickFolder() async {
    try {
      final selectedDir = await FilePickerPlatform.instance.getDirectoryPath();
      if (selectedDir != null) {
        final dir = Directory(selectedDir);
        if (await dir.exists()) {
          final rootPath = p.normalize(dir.path);
          // Preserve the root folder name itself (e.g., 'ProjectA')
          final folderName = p.basename(rootPath.trim().replaceAll(RegExp(r'[/\\]+$'), ''));

          // Fix: use async list() to avoid blocking the UI thread on large folders
          final List<FileMetadata> folderFiles = [];
          await for (final entity in dir.list(recursive: true, followLinks: false)) {
            if (entity is File) {
              final fullPath = p.normalize(entity.path);
              final relInside = p.relative(fullPath, from: rootPath).replaceAll('\\', '/');
              final relPath = '$folderName/$relInside';
              final size = await entity.length();

              folderFiles.add(FileMetadata(
                id: 'folder_file_${_selectedFiles.length + folderFiles.length}_${DateTime.now().millisecondsSinceEpoch}',
                name: p.basename(fullPath),
                relativePath: relPath,
                size: size,
                localAbsolutePath: fullPath,
              ));
            }
          }

          _selectedFiles.addAll(folderFiles);
          _rebuildSelectedPathSet();
          AppLogger.info('Picked folder "$folderName": $rootPath (${folderFiles.length} files total)');
          notifyListeners();
        }
      }
    } catch (e, st) {
      AppLogger.error('Failed to pick folder', e, st);
    }
  }

  void removeSelectedFile(String id) {
    _selectedFiles.removeWhere((f) => f.id == id);
    _rebuildSelectedPathSet();
    notifyListeners();
  }

  void removeSelectedFolder(String folderName) {
    _selectedFiles.removeWhere((f) =>
        f.relativePath == folderName ||
        f.relativePath.startsWith('$folderName/'));
    _rebuildSelectedPathSet();
    notifyListeners();
  }

  final Set<String> _selectedPathSet = {};

  void _rebuildSelectedPathSet() {
    _selectedPathSet
      ..clear()
      ..addAll(
        _selectedFiles
            .map((f) => f.localAbsolutePath)
            .whereType<String>(),
      );
  }

  void clearSelectedFiles() {
    _selectedFiles.clear();
    _selectedPathSet.clear();
    notifyListeners();
  }

  bool isPathSelected(String localPath) {
    return _selectedPathSet.contains(localPath);
  }

  void toggleFile(FileMetadata file) {
    final path = file.localAbsolutePath;
    if (path != null && _selectedPathSet.contains(path)) {
      _selectedFiles.removeWhere((f) => f.localAbsolutePath == path);
      _selectedPathSet.remove(path);
    } else {
      _selectedFiles.add(file);
      if (path != null) _selectedPathSet.add(path);
    }
    notifyListeners();
  }

  void replaceSelectedFiles(List<FileMetadata> files) {
    _selectedFiles
      ..clear()
      ..addAll(files);
    _rebuildSelectedPathSet();
    notifyListeners();
  }

  Future<void> addPathsFromSystem(List<String> paths) async {
    final List<FileMetadata> directFiles = [];
    for (final rawPath in paths) {
      final norm = p.normalize(rawPath);
      final type = FileSystemEntity.typeSync(norm);
      if (type == FileSystemEntityType.directory) {
        await addFolderDirectly(norm);
      } else if (type == FileSystemEntityType.file) {
        final f = File(norm);
        final size = await f.length();
        directFiles.add(FileMetadata(
          id: 'sys_path_${directFiles.length}_${DateTime.now().millisecondsSinceEpoch}',
          name: p.basename(norm),
          size: size,
          localAbsolutePath: norm,
        ));
      }
    }
    if (directFiles.isNotEmpty) {
      addFiles(directFiles);
    }
  }

  void addFiles(List<FileMetadata> files) {
    for (final file in files) {
      final path = file.localAbsolutePath;
      if (path != null && _selectedPathSet.add(path)) {
        _selectedFiles.add(file);
      } else if (path == null) {
        _selectedFiles.add(file);
      }
    }
    notifyListeners();
  }

  void removeFilesByPath(List<String> paths) {
    final pathSet = paths.toSet();
    _selectedFiles.removeWhere((f) => pathSet.contains(f.localAbsolutePath));
    _selectedPathSet.removeAll(pathSet);
    notifyListeners();
  }

  Future<void> addFolderDirectly(String folderPath) async {
    final dir = Directory(folderPath);
    if (!await dir.exists()) return;

    final rootPath = p.normalize(dir.path);
    final folderName = p.basename(rootPath.trim().replaceAll(RegExp(r'[/\\]+$'), ''));
    final List<FileMetadata> folderFiles = [];

    try {
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          final fullPath = p.normalize(entity.path);
          if (_selectedFiles.any((f) => f.localAbsolutePath == fullPath)) continue;

          final relInside = p.relative(fullPath, from: rootPath).replaceAll('\\', '/');
          final relPath = '$folderName/$relInside';
          final size = await entity.length();

          folderFiles.add(FileMetadata(
            id: 'folder_file_${_selectedFiles.length + folderFiles.length}_${DateTime.now().millisecondsSinceEpoch}',
            name: p.basename(fullPath),
            relativePath: relPath,
            size: size,
            localAbsolutePath: fullPath,
          ));
        }
      }
      _selectedFiles.addAll(folderFiles);
      _rebuildSelectedPathSet();
      notifyListeners();
    } catch (e, st) {
      AppLogger.error('Failed to add folder directly: $folderPath', e, st);
    }
  }

  final Map<String, DateTime> _standbyAttemptedAt = {};

  bool get _hasActiveDirectInterface {
    final ips = _myDevice?.ipAddresses ?? const [];
    if (ips.any((ip) => ip.startsWith('192.168.49.') || ip.startsWith('192.168.43.'))) {
      return true;
    }
    final ep = _activeSession?.activeEndpoint ?? '';
    return ep.contains('192.168.49.') || ep.contains('192.168.43.');
  }

  void dropPeerStandby(String peerId) {
    _transferManager?.dropStandbyConnection(peerId);
  }

  Future<void> _proactiveStandbyConnect(DeviceInfo peer) async {
    if (_myDevice == null || _transferManager == null) return;
    if (_transferManager!.hasActiveTransfer) return;
    if (_transferManager!.hasStandbyConnection(peer.id)) return;
    final peerHasDirectIp = peer.ipAddresses.any(
      (ip) => ip.startsWith('192.168.49.') || ip.startsWith('192.168.43.'),
    );
    if (_hasActiveDirectInterface && !peerHasDirectIp) {
      // Avoid opening home-router 192.168.1.x standby sockets while a direct P2P/Hotspot link is active.
      return;
    }
    final lastAttempt = _standbyAttemptedAt[peer.id];
    if (lastAttempt != null &&
        DateTime.now().difference(lastAttempt) < const Duration(seconds: 10)) {
      return;
    }
    if (peer.ipAddresses.isEmpty) return;

    _standbyAttemptedAt[peer.id] = DateTime.now();
    final localIps = await NetworkInterfaceHelper.getLocalIPv4Addresses();
    final orderedIps = NetworkInterfaceHelper.prioritizeTargetIps(
      peer.ipAddresses,
      localIps,
    );
    for (final ip in orderedIps) {
      if (ip == '127.0.0.1') continue;
      try {
        final socket = await Socket.connect(ip, peer.port, timeout: const Duration(seconds: 2));
        final connId = 'standby_outbound_${peer.id}_$ip';
        final conn = LanSocketConnection(connId, socket);

        // Send keepAlive packet declaring our full DeviceInfo so peers whose
        // inbound UDP port 53317 is blocked still discover us immediately over TCP.
        final regPacket = ProtocolPacket.fromJson(PacketType.keepAlive, {
          'deviceId': _myDevice!.id,
          'deviceName': _myDevice!.name,
          'device': _myDevice!.toJson(),
        });
        try {
          await conn.sendData(regPacket.toBytes());
          await conn.flush();
        } catch (_) {
          await conn.close(force: true);
          rethrow;
        }

        // Pass to our inbound listener so we can receive transfers initiated by the peer over this socket
        _transferManager?.registerStandbyConnection(peer.id, conn);
        _transferManager?.handleInboundConnection(conn);
        AppLogger.info('Established proactive standby channel to ${peer.name} ($ip:${peer.port})');
        break;
      } catch (_) {
        // Peer may be offline or unreachable
      }
    }
  }

  // =========================================================================
  // TRANSFER ACTIONS
  // =========================================================================

  Future<TransferSession?> sendToDevice(DeviceInfo targetDevice) async {
    if (_selectedFiles.isEmpty || _transferManager == null) return null;

    final files = List<FileMetadata>.from(_selectedFiles);
    clearSelectedFiles();

    if (_transferManager!.hasActiveTransfer) {
      AppLogger.info(
        'Active transfer in progress; queueing ${files.length} files for ${targetDevice.name}',
      );
      queueFilesForActivePeer(files, targetDevice: targetDevice);
      return _activeSession;
    }

    return _sendFilesNow(targetDevice, files);
  }

  Future<TransferSession?> _sendFilesNow(
    DeviceInfo targetDevice,
    List<FileMetadata> files,
  ) async {
    if (files.isEmpty || _transferManager == null) return null;
    try {
      final isDirectSubnet = targetDevice.ipAddresses.any(
        (ip) =>
            ip.startsWith('192.168.49.') ||
            ip.startsWith('192.168.43.') ||
            ip.startsWith('192.168.137.'),
      );
      final bandInfo = _wifiBandInfo;
      const streamCount = AppConstants.defaultParallelStreams;
      AppLogger.info(
        'sendToDevice requested to ${targetDevice.name} with ${files.length} files '
        '(streams=$streamCount direct=$isDirectSubnet band=${bandInfo?.band ?? 'unknown'} '
        'freq=${bandInfo?.frequencyMhz ?? 0}MHz linkSpeed=${bandInfo?.linkSpeedMbps ?? -1}Mbps)',
      );
      final session = await _transferManager!.sendFiles(
        targetDevice: targetDevice,
        files: files,
        parallelStreams: streamCount,
      );
      return session;
    } catch (e, st) {
      AppLogger.error('Send to device error to ${targetDevice.name}', e, st);
      return _activeSession;
    }
  }

  /// Refreshes local network/band state after a P2P/hotspot connection succeeds
  /// and optionally starts sending queued files.
  Future<void> completeHotspotConnection(
    HotspotConnectResult result, {
    bool sendFiles = true,
  }) async {
    if (!result.success || result.peer == null) return;
    try {
      _myDevice = await deviceInfoService.getLocalDeviceInfo();
      await refreshPhysicalLinkInfo();
    } catch (_) {}
    _transferManager?.dropStandbyConnection(result.peer!.id);
    if (sendFiles && _selectedFiles.isNotEmpty) {
      unawaited(sendToDevice(result.peer!));
    }
  }

  /// Connects to the network/peer described in a QR/upgrade payload
  /// (`omda_p2p_group`, `omda_hotspot`, or `omdashare_peer`) without starting a transfer.
  Future<HotspotConnectResult> connectToHotspot(
    Map<String, dynamic> payload, {
    AppStrings? strings,
    void Function(String status)? onStatus,
  }) async {
    final s = strings ??
        AppStrings.fromLocale(
          settingsService.locale ??
              WidgetsBinding.instance.platformDispatcher.locale,
        );
    final result = await HotspotConnector.connectFromQrPayload(
      payload,
      strings: s,
      onStatus: onStatus,
    );

    if (!result.success || result.peer == null) {
      return result;
    }

    // Refresh our own device IPs & band info after joining the new Wi-Fi/Hotspot network
    try {
      _myDevice = await deviceInfoService.getLocalDeviceInfo();
      await refreshPhysicalLinkInfo();
    } catch (_) {}

    _transferManager?.dropStandbyConnection(result.peer!.id);
    return result;
  }

  /// Connects to the network/peer described in a QR payload (`omda_p2p_group`,
  /// `omda_hotspot`, or `omdashare_peer`) and starts sending the selected files.
  Future<HotspotConnectResult> connectToHotspotAndSend(
    Map<String, dynamic> payload, {
    AppStrings? strings,
    void Function(String status)? onStatus,
  }) async {
    final result = await connectToHotspot(
      payload,
      strings: strings,
      onStatus: onStatus,
    );
    if (!result.success || result.peer == null) {
      return result;
    }

    if (_selectedFiles.isNotEmpty) {
      unawaited(sendToDevice(result.peer!));
    }

    return result;
  }

  /// Handles an inbound request from a peer (on slow 2.4GHz) asking this
  /// Android phone to open a 5GHz Wi-Fi Direct group.
  Future<Map<String, dynamic>> _handleUpgrade5GhzRequest() async {
    return {
      'success': false,
      'unsupported5Ghz': true,
      'error': '5GHz Wi-Fi Direct only supported on Android',
    };
  }

  /// Returns true on Windows when either the PC OR the target Android peer is
  /// on a slow 2.4GHz Wi-Fi link and both support 5GHz Direct.
  /// Disabled for Android-to-Android so tapping a phone from Home/Radar sends
  /// directly over the current Wi-Fi without interrupting with an upgrade popup.
  Future<bool> shouldOffer5GhzUpgrade(DeviceInfo peer) async {
    if (!Platform.isWindows) return false;
    if (peer.os.toLowerCase() != 'android') return false;
    if (!peer.supports5Ghz) return false;
    if (_unsupportedFiveGhzPeers.contains(peer.id)) return false;
    bool isDirectIp(String ip) =>
        ip.startsWith('192.168.49.') ||
        ip.startsWith('192.168.43.') ||
        ip.startsWith('192.168.137.');
    if (peer.ipAddresses.any(isDirectIp) ||
        (_myDevice?.ipAddresses.any(isDirectIp) ?? false)) {
      return false;
    }

    await refreshPhysicalLinkInfo();
    final info = _wifiBandInfo;
    if (info == null) return false;
    if (!info.supports5Ghz) return false; // Local adapter is 2.4GHz-only

    final localIs24Ghz = _normalizeBand(info.band) == '2.4GHz';
    final peerIs24Ghz = peer.isOn24Ghz;
    return localIs24Ghz || peerIs24Ghz;
  }

  /// Asks the target Android phone to open a 5GHz Direct group and switches
  /// this device (Windows or Android) to it without starting a transfer.
  Future<HotspotConnectResult> upgradeTo5GhzOnly(
    DeviceInfo peer, {
    AppStrings? strings,
    void Function(String status)? onStatus,
  }) async {
    final s = strings ??
        AppStrings.fromLocale(
          settingsService.locale ??
              WidgetsBinding.instance.platformDispatcher.locale,
        );
    if (_transferManager == null) {
      return const HotspotConnectResult(success: false, errorMessage: 'Transfer manager not ready');
    }
    try {
      onStatus?.call(s.activating5GhzMobile);
      final resp = await _transferManager!.request5GhzUpgrade(peer);
      if (resp['success'] != true) {
        if (resp['unsupported5Ghz'] == true) {
          _unsupportedFiveGhzPeers.add(peer.id);
        }
        return HotspotConnectResult(
          success: false,
          errorMessage: resp['error']?.toString() ?? 'Upgrade rejected',
        );
      }
      return await connectToHotspot(
        resp,
        strings: s,
        onStatus: onStatus,
      );
    } catch (e) {
      return HotspotConnectResult(success: false, errorMessage: e.toString());
    }
  }

  /// Asks the target Android phone to open a 5GHz Direct group, switches
  /// this device (Windows or Android) to it automatically, and begins sending
  /// the selected files.
  Future<HotspotConnectResult> upgradeTo5GhzAndSend(
    DeviceInfo peer, {
    AppStrings? strings,
    void Function(String status)? onStatus,
  }) async {
    final result = await upgradeTo5GhzOnly(
      peer,
      strings: strings,
      onStatus: onStatus,
    );
    if (result.success && result.peer != null && _selectedFiles.isNotEmpty) {
      unawaited(sendToDevice(result.peer!));
    }
    return result;
  }

  // =========================================================================
  // TWO-WAY PAIRED ROOM
  // =========================================================================

  Future<DeviceInfo?> startPairedRoomHandshake({
    required DeviceInfo targetPeer,
    required String code,
    String? localIp,
    required bool isDirect5Ghz,
    void Function(VoidCallback cancel)? onCancelHandle,
  }) async {
    if (_transferManager == null) return null;
    final paired = await _transferManager!.requestPairRoom(
      targetDevice: targetPeer,
      code: code,
      localIp: localIp,
      onCancelHandle: onCancelHandle,
    );
    if (paired != null) {
      _pairedPeer = paired;
      _pairSessionId = CryptoUtils.generateSessionToken(8);
      _pairedViaDirect5Ghz = isDirect5Ghz;
      _transferManager!.activePairedPeerId = paired.id;
      notifyListeners();
    }
    return paired;
  }

  Future<bool> _handlePairRoomRequested(DeviceInfo peer, String code) async {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null || _pairApprovalOpen) return false;
    _pairApprovalOpen = true;

    final s = AppStrings.fromLocale(
      settingsService.locale ??
          WidgetsBinding.instance.platformDispatcher.locale,
    );

    try {
      final accepted = await showModalBottomSheet<bool>(
        context: ctx,
        useRootNavigator: true,
        isDismissible: false,
        enableDrag: false,
        isScrollControlled: true,
        builder: (sheetCtx) {
          final theme = Theme.of(sheetCtx);
          final isDark = theme.brightness == Brightness.dark;
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) Navigator.pop(sheetCtx, false);
            },
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        AppAvatar(
                          child: DeviceSvgIcon(deviceType: peer.deviceType),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.peerWantsToConnect(peer.name),
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                s.pairingCodeLabel,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDark
                                      ? AppTheme.darkMuted
                                      : AppTheme.mutedLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    PinCodeBoxes(code: code, isDark: isDark),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(sheetCtx, false),
                            child: Text(s.reject),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () => Navigator.pop(sheetCtx, true),
                            child: Text(s.accept),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
      return accepted == true;
    } finally {
      _pairApprovalOpen = false;
    }
  }

  void _handlePairRoomEstablished(DeviceInfo peer) {
    _pairedPeer = peer;
    _pairSessionId ??= CryptoUtils.generateSessionToken(8);
    _pairedViaDirect5Ghz = peer.ipAddresses.any(
      (ip) => ip.startsWith('192.168.49.') || ip.startsWith('192.168.137.'),
    );
    _transferManager?.activePairedPeerId = peer.id;
    notifyListeners();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = rootNavigatorKey.currentState;
      if (nav == null) return;
      nav.popUntil((route) => route is! PopupRoute);
      if (PairedSessionScreen.isOpen) return;
      if (ReceiveQrScreen.isOpen) {
        nav.pushReplacement(
          MaterialPageRoute(
            builder: (_) => PairedSessionScreen(controller: this),
          ),
        );
      } else {
        nav.push(
          MaterialPageRoute(
            builder: (_) => PairedSessionScreen(controller: this),
          ),
        );
      }
    });
  }

  Future<void> requestPeerOpenReceiveQr(DeviceInfo peer) async {
    if (_transferManager == null) return;
    await _transferManager!.sendOpenReceiveQr(peer);
  }

  void _handleOpenReceiveQrRequested() {
    if (ReceiveQrScreen.isOpen || isInPairedSession || _hasLiveActiveSession) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null || ReceiveQrScreen.isOpen) return;
      PreparationsScreen.proceed(
        context: ctx,
        isSender: false,
        onReadyBuilder: () => ReceiveQrScreen(controller: this),
      );
    });
  }

  void _handlePairRoomDisconnected(String peerId) {
    if (_pairedPeer?.id != peerId) return;
    _pairedPeer = null;
    _pairedViaDirect5Ghz = false;
    _transferManager?.activePairedPeerId = null;
    unawaited(disconnectAndCleanup());
    notifyListeners();
  }

  Future<void> leavePairedSession() async {
    final peer = _pairedPeer;
    _pairedPeer = null;
    _pairSessionId = null;
    _pairedViaDirect5Ghz = false;
    _transferManager?.activePairedPeerId = null;
    if (peer != null && _transferManager != null) {
      try {
        await _transferManager!
            .sendPairRoomDisconnect(peer)
            .timeout(const Duration(milliseconds: 500), onTimeout: () {});
      } catch (_) {}
    }
    await disconnectAndCleanup();
  }

  void _checkAndDispatchQueuedFiles(DeviceInfo fallbackPeer) {
    if (_queuedTransfers.isEmpty) return;
    final next = _queuedTransfers.removeAt(0);
    final target = next.target ?? fallbackPeer;
    notifyListeners();

    AppLogger.info('Auto-dispatching ${next.files.length} queued files to ${target.name}...');
    _queuedDispatchTimer?.cancel();
    _queuedDispatchTimer = Timer(const Duration(milliseconds: 600), () {
      _queuedDispatchTimer = null;
      if (_transferManager == null) return;
      unawaited(_sendFilesNow(target, next.files));
    });
  }

  Future<void> pauseTransfer() async {
    await _transferManager?.pauseTransfer();
  }

  Future<void> resumeTransfer() async {
    await _transferManager?.resumeTransfer();
  }

  Future<void> cancelTransfer() async {
    await _transferManager?.cancelTransfer();
  }

  void clearActiveSession() {
    _activeSession = null;
    notifyListeners();
  }

  /// Ends the active [TransferScreen] cleanly: if inside a paired room,
  /// cancels any in-flight transfer and clears the active session while keeping
  /// the paired 5GHz/LAN room open; otherwise runs [disconnectAndCleanup].
  Future<void> finishActiveScreenSession() async {
    if (isInPairedSession) {
      final active = _activeSession;
      final isStillRunning = active != null &&
          (active.status == TransferStatus.transferring ||
              active.status == TransferStatus.paused ||
              active.status == TransferStatus.connecting ||
              active.status == TransferStatus.waitingApproval);
      if (isStillRunning) {
        _rememberSession(_dismissedSessionIds, active.sessionId);
        try {
          await cancelTransfer().timeout(const Duration(milliseconds: 500));
        } catch (_) {}
      }
      clearActiveSession();
    } else {
      await disconnectAndCleanup();
    }
  }

  /// Cancels active transfer (if still running), clears session, stops foreground
  /// service, and tears down Wi-Fi Direct / Hotspot / Windows Wi-Fi switch
  /// asynchronously so the UI never blocks when tapping Done or Cancel.
  Future<void> disconnectAndCleanup() async {
    _queuedDispatchTimer?.cancel();
    _queuedDispatchTimer = null;

    final active = _activeSession;
    if (active != null) {
      _rememberSession(_dismissedSessionIds, active.sessionId);
    }
    final isStillRunning = active != null &&
        (active.status == TransferStatus.transferring ||
            active.status == TransferStatus.paused ||
            active.status == TransferStatus.connecting ||
            active.status == TransferStatus.waitingApproval);

    if (isStillRunning) {
      try {
        await cancelTransfer().timeout(const Duration(milliseconds: 500));
      } catch (_) {}
    }

    clearActiveSession();
    clearSelectedFiles();
    _queuedTransfers.clear();
    _pairedPeer = null;
    _pairSessionId = null;
    _pairedViaDirect5Ghz = false;
    _transferManager?.activePairedPeerId = null;

    if (Platform.isWindows && WindowsHotspotService.hasActiveHotspotSwitch) {
      unawaited(() async {
        try {
          await WindowsHotspotService.restorePreviousWifi();
          _myDevice = await deviceInfoService.getLocalDeviceInfo();
          _transferManager?.myDevice = _myDevice!;
          _discoveryService.updateLocalDevice(_myDevice!);
          await refreshPhysicalLinkInfo();
        } catch (_) {}
      }());
    }
    notifyListeners();
  }

  Future<void> updateSaveDirectory(String path) async {
    await settingsService.setSaveDirectory(path);
    storageService.setCustomSaveDirectory(path);
    _transferManager?.saveDirectory = path;
    notifyListeners();
  }

  void _recordHistory(TransferSession session) {
    final now = session.endTime ?? DateTime.now();
    final files = session.manifest.files.map((f) {
      final resolvedPath =
          session.fileLocalPaths[f.id] ?? f.localAbsolutePath ?? '';
      return HistoryFileEntry(
        name: f.name,
        path: resolvedPath,
        size: f.size,
        isSender: session.isSender,
        timestamp: now,
      );
    }).toList();

    final item = HistoryItem(
      id: CryptoUtils.generateSessionToken(8),
      sessionId: session.sessionId,
      pairSessionId: _pairSessionId ?? '',
      peerName: session.peerDevice.name,
      peerDeviceType: session.peerDevice.deviceType.name,
      isSender: session.isSender,
      hasSentFiles: session.isSender,
      hasReceivedFiles: !session.isSender,
      fileCount: session.totalFiles,
      totalBytes: session.totalBytes,
      timestamp: now,
      fileNames: files.map((f) => f.name).toList(),
      filePaths: files
          .map((f) => f.path)
          .where((p) => p.isNotEmpty)
          .toList(),
      files: files,
      status: session.status.name,
    );
    historyService.addEntry(item);
  }

  @override
  void dispose() {
    _queuedDispatchTimer?.cancel();
    _bandRefreshTimer?.cancel();
    _peersSub?.cancel();
    _sessionSub?.cancel();
    _reverseConnectSub?.cancel();
    _discoveryService.dispose();
    _transferManager?.dispose();
    super.dispose();
  }
}
