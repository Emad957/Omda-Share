import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import '../../core/constants.dart';
import '../../core/crypto_utils.dart';
import '../../core/encryption_service.dart';
import '../../core/logger.dart';
import '../../core/speed_calculator.dart';
import '../../domain/models/device_info.dart';
import '../../domain/models/file_manifest.dart';
import '../../domain/models/file_metadata.dart';
import '../../domain/models/protocol_packet.dart';
import '../../domain/models/reverse_connect_signal.dart';
import '../../domain/models/transfer_session.dart';
import '../../domain/transports/transfer_transport.dart';
import '../transports/lan/lan_transport.dart';
import '../transports/lan/network_interface_helper.dart';
import 'package:flutter/foundation.dart';
import 'chunk_receiver.dart';
import 'chunk_streamer.dart';

/// Top-level isolate worker for full-file SHA-256 calculation (no closure context captured)
Future<String> computeFileSha256TopLevel(String path) async {
  final digest = await File(path).openRead().transform(sha256).single;
  return digest.toString();
}

class SecurityException implements Exception {
  final String message;
  SecurityException(this.message);
  @override
  String toString() => 'SecurityException: $message';
}

class TransferManager {
  final TransferTransport transport;
  DeviceInfo myDevice;
  String saveDirectory;
  final Future<bool> Function(FileManifest manifest)? onApprovalRequired;
  final Future<void> Function(ReverseConnectSignal signal, {List<String>? targetIps})? onSendReverseSignal;

  /// Called when a peer that scanned our QR asks us to send it files.
  final void Function(DeviceInfo requester)? onTransferRequested;
  /// Called when a PC peer on slow 2.4GHz asks this Android phone to open a 5GHz Direct group.
  final Future<Map<String, dynamic>> Function()? onUpgrade5GhzRequested;
  /// Called when a peer sends encrypted clipboard/text content.
  final void Function(DeviceInfo sender, String text)? onClipboardTextReceived;
  /// Called when a peer requests to enter a two-way paired room with [code].
  final Future<bool> Function(DeviceInfo peer, String code)? onPairRoomRequested;
  /// Called after [pairRoomResponse] (accepted=true) was delivered to the peer.
  final void Function(DeviceInfo peer)? onPairRoomEstablished;
  /// Called when the paired peer leaves/disconnects the paired room.
  final void Function(String peerId)? onPairRoomDisconnected;
  /// Called when a peer asks this device to open its Receive QR screen.
  final void Function()? onOpenReceiveQrRequested;
  /// Called when a peer identifies itself over an inbound TCP keepAlive.
  final void Function(DeviceInfo peer)? onPeerDiscovered;
  final Set<String> trustedDeviceIds;
  final bool requireEncryption;

  /// Peer ID currently in an active two-way paired room (auto-accepts manifests).
  String? activePairedPeerId;

  final StreamController<TransferSession> _sessionStreamController =
      StreamController<TransferSession>.broadcast();
  TransferSession? _activeSession;
  SecretKey? _activeSessionKey;

  final Map<String, ChunkReceiver> _activeReceivers = {};
  final Map<String, int> _activeResumeOffsets = {};
  final Map<String, Completer<TransportConnection>> _pendingReverseConnections = {};
  final Map<String, Completer<bool>> _pendingPingPongs = {};
  final Map<String, TransportConnection> _standbyPeerConnections = {};

  bool _isPaused = false;
  bool _isCancelled = false;
  bool _outboundTransferBusy = false;
  bool _inboundTransferBusy = false;
  TransportConnection? _activeControlConn;
  List<TransportConnection> _activeDataConnections = [];
  Future<void> _controlWriteChain = Future<void>.value();
  bool _progressSendInFlight = false;

  // Speed calculation with 2.0s sliding window & EMA smoothing
  final SpeedCalculator _speedCalculator = SpeedCalculator(
    windowDuration: const Duration(milliseconds: 2000),
    smoothingFactor: 0.35,
  );
  Timer? _speedTimer;

  /// Stall watchdog state: bytes seen on the previous tick and how many
  /// consecutive ticks saw no movement while a transfer is in flight.
  int _watchdogBytes = -1;
  int _watchdogTicks = 0;

  TransferManager({
    required this.transport,
    required this.myDevice,
    required this.saveDirectory,
    this.onApprovalRequired,
    this.onSendReverseSignal,
    this.onTransferRequested,
    this.onUpgrade5GhzRequested,
    this.onClipboardTextReceived,
    this.onPairRoomRequested,
    this.onPairRoomEstablished,
    this.onPairRoomDisconnected,
    this.onOpenReceiveQrRequested,
    this.onPeerDiscovered,
    Set<String>? trustedDeviceIds,
    this.autoAcceptTrusted = true,
    this.requireEncryption = true,
  }) : trustedDeviceIds = trustedDeviceIds ?? {};

  /// Whether a transfer from a paired device may start without a prompt.
  /// Mirrors the "always accept from this device" setting.
  bool autoAcceptTrusted;

  Stream<TransferSession> get sessionStream => _sessionStreamController.stream;
  TransferSession? get activeSession => _activeSession;
  int? get boundPort => transport.boundPort;
  bool get hasActiveTransfer =>
      _outboundTransferBusy ||
      _inboundTransferBusy ||
      (_activeSession != null &&
          (_activeSession!.status == TransferStatus.connecting ||
              _activeSession!.status == TransferStatus.waitingApproval ||
              _activeSession!.status == TransferStatus.transferring ||
              _activeSession!.status == TransferStatus.paused));

  void registerStandbyConnection(String deviceId, TransportConnection connection) {
    final prev = _standbyPeerConnections.remove(deviceId);
    if (prev != null &&
        !identical(prev, connection) &&
        !identical(prev, _activeControlConn) &&
        !_activeDataConnections.contains(prev) &&
        prev.isConnected) {
      unawaited(
        (prev is LanSocketConnection ? prev.close(force: true) : prev.close())
            .catchError((_) {}),
      );
    }
    _standbyPeerConnections[deviceId] = connection;
    AppLogger.info('Registered standby peer channel for device $deviceId');
  }

  bool hasStandbyConnection(String deviceId) =>
      _standbyPeerConnections[deviceId]?.isConnected == true;

  /// Waits for a reverse ping pong (`handshakeResponse` with `isPong: true`)
  /// matching [sessionId]. Returns `false` on timeout.
  Future<bool> waitForPingPong(
    String sessionId, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final completer = Completer<bool>();
    _pendingPingPongs[sessionId] = completer;
    try {
      return await completer.future.timeout(timeout, onTimeout: () => false);
    } finally {
      _pendingPingPongs.remove(sessionId);
    }
  }

  Future<void> startListening({int port = AppConstants.defaultTransferPort}) async {
    AppLogger.info('TransferManager startListening on port $port');
    await transport.startListening(
      port: port,
      onIncomingConnection: handleInboundConnection,
    );
  }

  Future<void> dispose() async {
    _speedTimer?.cancel();
    await cancelTransfer('Manager disposed');
    await transport.stop();
    await _sessionStreamController.close();
  }

  // =========================================================================
  // ENCRYPTED CLIPBOARD / TEXT BEAM
  // =========================================================================

  Future<bool> sendClipboardText({
    required DeviceInfo targetDevice,
    required String text,
  }) async {
    if (text.isEmpty) return false;
    final sessionId = CryptoUtils.generateSessionToken(16);
    final myKeyPair = await EncryptionService.generateKeyPair();
    final myPublicKeyBytes = await EncryptionService.getPublicKeyBytes(myKeyPair);

    TransportConnection? controlConn;
    try {
      controlConn = await transport.connect(targetDevice: targetDevice);
      final hsReq = ProtocolPacket.fromJson(PacketType.handshakeRequest, {
        'sessionId': sessionId,
        'senderDevice': myDevice.toJson(),
        'protocolVersion': AppConstants.protocolVersion,
        'publicKey': base64Encode(myPublicKeyBytes),
        'isClipboard': true,
      });
      await controlConn.sendData(hsReq.toBytes());
      await controlConn.flush();

      final hsRespPacket = await _waitForPacket(
        controlConn,
        PacketType.handshakeResponse,
        timeout: AppConstants.handshakeTimeout,
      );
      final hsRespJson = hsRespPacket.asJson;
      if (hsRespJson['accepted'] != true) return false;

      final peerPubKeyBase64 = hsRespJson['publicKey'] as String?;
      if (peerPubKeyBase64 == null) {
        throw SecurityException('Receiver did not return an encryption public key');
      }

      final sessionKey = await EncryptionService.deriveSessionKey(
        myKeyPair: myKeyPair,
        peerPublicKeyBytes: base64Decode(peerPubKeyBase64),
        sessionId: sessionId,
      );

      final plaintext = Uint8List.fromList(utf8.encode(text));
      final encryptedBytes = await EncryptionService.encryptPayload(
        plaintext: plaintext,
        secretKey: sessionKey,
        sequenceNumber: 0,
        isSender: true,
      );

      final clipPacket = ProtocolPacket.fromJson(PacketType.clipboardText, {
        'sessionId': sessionId,
        'encryptedText': base64Encode(encryptedBytes),
      });
      await controlConn.sendData(clipPacket.toBytes());
      await controlConn.flush();

      final ackPacket = await _waitForPacket(
        controlConn,
        PacketType.handshakeResponse,
        timeout: const Duration(seconds: 8),
      );
      return ackPacket.asJson['accepted'] == true;
    } catch (e, st) {
      AppLogger.error('Clipboard beam failed to ${targetDevice.name}', e, st);
      return false;
    } finally {
      try {
        await controlConn?.close();
      } catch (_) {}
    }
  }

  // =========================================================================
  // SENDER FLOW
  // =========================================================================

  Future<TransferSession> sendFiles({
    required DeviceInfo targetDevice,
    required List<FileMetadata> files,
    int parallelStreams = AppConstants.defaultParallelStreams,
  }) async {
    if (hasActiveTransfer) {
      throw StateError('Another transfer session is already in progress');
    }
    _outboundTransferBusy = true;
    _isCancelled = false;
    _isPaused = false;

    final sessionId = CryptoUtils.generateSessionToken(16);
    final myKeyPair = await EncryptionService.generateKeyPair();
    final myPublicKeyBytes = await EncryptionService.getPublicKeyBytes(myKeyPair);

    final targetEndpoint = '${targetDevice.ipAddresses.isNotEmpty ? targetDevice.ipAddresses.first : "127.0.0.1"}:${targetDevice.port}';

    final manifest = FileManifest(
      sessionId: sessionId,
      senderDevice: myDevice,
      files: files,
      pairingCode: '------',
    );

    final session = TransferSession(
      sessionId: sessionId,
      peerDevice: targetDevice,
      isSender: true,
      manifest: manifest,
      connectionType: transport.type,
      status: TransferStatus.connecting,
      stage: TransferStage.connecting,
      activeEndpoint: targetEndpoint,
      startTime: DateTime.now(),
    );

    _activeSession = session;
    _emitSession();

    TransportConnection? controlConn;
    StreamSubscription<Uint8List>? ctrlSub;
    List<TransportConnection> dataConnections = [];
    Timer? stallWatchdog;
    bool watchdogFired = false;

    void resetWatchdog(String stageName, {Duration timeout = const Duration(seconds: 8)}) {
      stallWatchdog?.cancel();
      stallWatchdog = Timer(timeout, () {
        if (!_isCancelled &&
            session.totalBytes > 0 &&
            session.transferredBytes == 0 &&
            session.stage != TransferStage.waitingApproval &&
            session.status != TransferStatus.completed &&
            session.status != TransferStatus.failed &&
            session.status != TransferStatus.cancelled) {
          watchdogFired = true;
          final err = 'Transfer stalled (${timeout.inSeconds}s timeout) during stage [${session.stage.name}] to $targetEndpoint. Check Windows Firewall or local Wi-Fi router AP Isolation.';
          AppLogger.error(err);
          _isCancelled = true;
          session.status = TransferStatus.failed;
          session.stage = TransferStage.failed;
          session.errorMessage = err;
          session.endTime = DateTime.now();
          _stopSpeedMonitoring();
          _emitSession();
          _forceCloseConnections(dataConnections, controlConn);
        }
      });
    }

    try {
      AppLogger.info('Initiating transfer session $sessionId to ${targetDevice.name} at $targetEndpoint');

      bool approvalReached = false;
      bool forceFreshConnect = false;
      late Map<String, int> resumeOffsets;
      late SecretKey sessionKey;

      for (int attempt = 0; attempt < 2; attempt++) {
        bool usedStandby = false;
        try {
          resetWatchdog('connecting');

          // Check if we already have an active standby connection from the peer (Instant VPN/Firewall bypass).
          // When targeting a direct P2P / Hotspot address (192.168.49.* / .43.*), only reuse a standby
          // socket that is ALSO on that direct link — never hijack back onto the slow router LAN socket.
          final targetIsDirectLink = targetDevice.ipAddresses.any(
            (ip) =>
                ip.startsWith('192.168.49.') ||
                ip.startsWith('192.168.43.') ||
                ip.startsWith('192.168.137.'),
          );
          final existingStandby =
              forceFreshConnect ? null : _standbyPeerConnections[targetDevice.id];
          final standbyRemoteIp = existingStandby is LanSocketConnection
              ? existingStandby.remoteAddress.replaceFirst('::ffff:', '')
              : '';
          final standbyMatchesDirectLink = !targetIsDirectLink ||
              (standbyRemoteIp.startsWith('192.168.49.') ||
                  standbyRemoteIp.startsWith('192.168.43.') ||
                  standbyRemoteIp.startsWith('192.168.137.'));

          if (existingStandby != null &&
              existingStandby.isConnected &&
              standbyMatchesDirectLink) {
            AppLogger.info('Reusing active pre-connected standby TCP channel from ${targetDevice.name}!');
            controlConn = _standbyPeerConnections.remove(targetDevice.id)!;
            _activeControlConn = controlConn;
            usedStandby = true;
            session.activeEndpoint = '$targetEndpoint (Standby Channel - Instant VPN Bypass)';
          } else {
            if (existingStandby != null && !standbyMatchesDirectLink) {
              _standbyPeerConnections.remove(targetDevice.id);
              try { await existingStandby.close(); } catch (_) {}
            }
            // 1. TCP Connect (Direct with snappy timeout, automatic Reverse TCP fallback for VPN/Proxy bypass)
            try {
              controlConn = await transport.connect(targetDevice: targetDevice);
              if (_isCancelled) {
                await controlConn.close();
                throw StateError('Transfer cancelled during connect');
              }
              _activeControlConn = controlConn;
              AppLogger.info('TCP Control channel established to $targetEndpoint');
            } catch (directErr) {
              AppLogger.warning('Direct TCP connect to ${targetDevice.name} ($targetEndpoint) failed: $directErr. Triggering Reverse Connection Fallback (VPN/Proxy bypass)...');

              if (onSendReverseSignal != null) {
                session.stage = TransferStage.connecting;
                session.activeEndpoint = '${targetDevice.name} (Reverse Channel Fallback...)';
                _emitSession();

                // Reset watchdog with a generous 15-second window so reverse connection has time to complete
                resetWatchdog('reverse_connecting', timeout: const Duration(seconds: 15));

                final reverseCompleter = Completer<TransportConnection>();
                _pendingReverseConnections[sessionId] = reverseCompleter;

                final rawMyIps = await NetworkInterfaceHelper.getLocalIPv4Addresses();
                final myIps = NetworkInterfaceHelper.prioritizeTargetIps(
                  rawMyIps,
                  targetDevice.ipAddresses,
                );
                final reverseSignal = ReverseConnectSignal(
                  targetDeviceId: targetDevice.id,
                  sessionId: sessionId,
                  senderDevice: myDevice,
                  senderIps: myIps,
                  senderPort: transport.boundPort ?? AppConstants.defaultTransferPort,
                );

                await onSendReverseSignal!(reverseSignal, targetIps: targetDevice.ipAddresses);

                try {
                  controlConn = await reverseCompleter.future.timeout(const Duration(seconds: 10));
                  _activeControlConn = controlConn;
                  session.activeEndpoint = '$targetEndpoint (Reverse TCP Channel - VPN Bypass Active)';
                  AppLogger.info('Successfully established Reverse TCP channel from ${targetDevice.name}!');
                } catch (reverseTimeout) {
                  _pendingReverseConnections.remove(sessionId);
                  throw Exception('Could not connect to ${targetDevice.name}: Direct TCP timed out ($directErr) and Reverse TCP timed out. Please check if both devices are on the same Wi-Fi network and OmdaShare is running.');
                }
              } else {
                rethrow;
              }
            }
          }

          await ctrlSub?.cancel();
          final ctrlDecoder = PacketStreamDecoder();
          ctrlSub = controlConn.incomingStream.listen((data) {
            final packets = ctrlDecoder.feed(data);
            for (final pkt in packets) {
              final isTerminal = session.status == TransferStatus.completed ||
                  session.status == TransferStatus.failed ||
                  session.status == TransferStatus.cancelled;
              if (isTerminal) continue;

              try {
                if (pkt.type == PacketType.transferProgress) {
                  final json = pkt.asJson;
                  final rxTransferred = (json['transferredBytes'] as num?)?.toInt();
                  final rxSpeed = (json['currentSpeed'] as num?)?.toDouble();
                  final rxEta = (json['etaSeconds'] as num?)?.toInt();
                  final rxFileBytes = json['fileBytes'] as Map<String, dynamic>?;

                  if (rxTransferred != null) session.transferredBytes = rxTransferred;
                  if (rxSpeed != null) session.currentSpeedBytesPerSec = rxSpeed;
                  if (rxEta != null) session.etaSeconds = rxEta;
                  if (rxFileBytes != null) {
                    for (final entry in rxFileBytes.entries) {
                      session.fileBytesTransferred[entry.key] = (entry.value as num).toInt();
                    }
                  }
                  _emitSession();
                } else if (pkt.type == PacketType.pauseTransfer) {
                  _isPaused = true;
                  session.status = TransferStatus.paused;
                  _emitSession();
                } else if (pkt.type == PacketType.resumeTransfer) {
                  _isPaused = false;
                  session.status = TransferStatus.transferring;
                  _emitSession();
                } else if (pkt.type == PacketType.cancelTransfer) {
                  _isCancelled = true;
                  _isPaused = false;
                  stallWatchdog?.cancel();
                  session.status = TransferStatus.cancelled;
                  session.stage = TransferStage.failed;
                  session.errorMessage = 'PEER_CANCELLED';
                  session.endTime = DateTime.now();
                  _stopSpeedMonitoring();
                  _emitSession();
                  _forceCloseConnections(_activeDataConnections, _activeControlConn ?? controlConn);
                }
              } catch (e) {
                AppLogger.warning('Malformed control packet ${pkt.type.name}: $e');
              }
            }
          });

          // 2. Handshake Request
          session.stage = TransferStage.handshake;
          resetWatchdog('handshake');
          _emitSession();

          final handshakePacket = ProtocolPacket.fromJson(PacketType.handshakeRequest, {
            'sessionId': sessionId,
            'senderDevice': myDevice.toJson(),
            'publicKey': base64Encode(myPublicKeyBytes),
            'requireEncryption': requireEncryption,
          });
          await _sendControlPacket(controlConn, handshakePacket, flush: true);
          AppLogger.info('Sent handshakeRequest to $targetEndpoint');

          // Wait for Handshake Response
          final handshakeResponse = await _waitForPacket(
            controlConn,
            PacketType.handshakeResponse,
            timeout: const Duration(seconds: 15),
          );

          final hsJson = handshakeResponse.asJson;
          final bool accepted = hsJson['accepted'] as bool? ?? false;
          if (!accepted) {
            final reason = hsJson['reason'] as String? ?? 'Receiver rejected handshake';
            throw Exception(reason);
          }

          // 3. Key Exchange & PIN Derivation
          session.stage = TransferStage.keyExchange;
          resetWatchdog('keyExchange');
          _emitSession();

          final receiverPublicKeyBase64 = hsJson['publicKey'] as String?;
          if (receiverPublicKeyBase64 == null) {
            throw SecurityException('Receiver did not provide encryption public key');
          }

          final receiverPublicKeyBytes = base64Decode(receiverPublicKeyBase64);
          sessionKey = await EncryptionService.deriveSessionKey(
            myKeyPair: myKeyPair,
            peerPublicKeyBytes: receiverPublicKeyBytes,
            sessionId: sessionId,
          );

          final pin = await EncryptionService.deriveVerificationPin(
            sessionKey: sessionKey,
            sessionId: sessionId,
          );

          final updatedManifest = FileManifest(
            sessionId: sessionId,
            senderDevice: myDevice,
            files: files,
            pairingCode: pin,
          );

          session.manifest = updatedManifest;
          _activeSessionKey = sessionKey;
          AppLogger.info('Key exchange success! Derived PIN: $pin for session $sessionId');
          _emitSession();

          // 4. Manifest Exchange
          session.stage = TransferStage.manifestNegotiation;
          resetWatchdog('manifest');
          _emitSession();

          final manifestPacket = ProtocolPacket.fromJson(
            PacketType.manifestRequest,
            updatedManifest.toJson(),
          );
          await _sendControlPacket(controlConn, manifestPacket, flush: true);
          AppLogger.info('Sent manifestRequest (${files.length} files, ${manifest.totalBytes} bytes) to $targetEndpoint');

          // Wait for Manifest Response (Recipient may take up to 60s to inspect files and tap Accept)
          session.stage = TransferStage.waitingApproval;
          stallWatchdog?.cancel(); // Do not stall while user is actively reviewing approval prompt
          approvalReached = true;
          _emitSession();

          final manifestResponse = await _waitForPacket(
            controlConn,
            PacketType.manifestResponse,
            timeout: const Duration(seconds: 60),
          );

          final mfJson = manifestResponse.asJson;
          final mfAccepted = mfJson['accepted'] as bool? ?? false;
          if (!mfAccepted) {
            final reason = mfJson['reason'] as String? ?? 'Transfer declined by receiver';
            throw Exception(reason);
          }

          resumeOffsets = (mfJson['resumeOffsets'] as Map<String, dynamic>?)?.map(
                (k, v) => MapEntry(k, (v as num).toInt().clamp(0, 1 << 62)),
              ) ??
              {};

          AppLogger.info('Manifest accepted by receiver. Resume offsets: $resumeOffsets');
          break;
        } catch (e) {
          if (attempt == 0 && usedStandby && !approvalReached && !_isCancelled && !watchdogFired) {
            AppLogger.warning(
              'Reused standby channel to ${targetDevice.name} failed before approval ($e); retrying with a fresh TCP connection...',
            );
            await ctrlSub?.cancel();
            ctrlSub = null;
            _forceCloseConnections(const [], controlConn);
            controlConn = null;
            _activeControlConn = null;
            forceFreshConnect = true;
            continue;
          }
          rethrow;
        }
      }

      // 5. Open Parallel Data Channels
      session.stage = TransferStage.dataChannels;
      resetWatchdog('dataChannels', timeout: const Duration(seconds: 15));
      _emitSession();

      final hasAnyResume = resumeOffsets.values.any((off) => off > 0);
      final allResumed = files.every((f) => (resumeOffsets[f.id] ?? 0) > 0);
      final activeControlConn = controlConn!;
      if (parallelStreams > 1 && !(hasAnyResume && allResumed)) {
        final rawRemote = activeControlConn is LanSocketConnection
            ? activeControlConn.remoteAddress.replaceFirst('::ffff:', '')
            : '';
        final dataTarget = (rawRemote.isNotEmpty && rawRemote != '127.0.0.1')
            ? targetDevice.copyWith(ipAddresses: [rawRemote])
            : targetDevice;
        try {
          dataConnections = await transport.connectDataChannels(
            targetDevice: dataTarget,
            count: parallelStreams,
          );
          AppLogger.info('Connected ${dataConnections.length} parallel data channels');
        } catch (e) {
          AppLogger.warning('Failed to open secondary data channels, falling back to control channel: $e');
          dataConnections = [activeControlConn];
        }
      }

      if (_isCancelled ||
          session.status == TransferStatus.failed ||
          session.status == TransferStatus.cancelled ||
          !activeControlConn.isConnected) {
        throw StateError('Transfer aborted before streaming (${session.status.name})');
      }

      if (dataConnections.isEmpty) {
        dataConnections = [activeControlConn];
      }
      _activeDataConnections = List<TransportConnection>.from(dataConnections);

      session.stage = TransferStage.firstChunk;
      if (session.totalBytes == 0) {
        stallWatchdog?.cancel();
      } else {
        resetWatchdog('firstChunk');
      }
      _emitSession();

      // 6. Execute File Streaming
      await _executeFileStreaming(
        session: session,
        controlConn: activeControlConn,
        dataConnections: dataConnections,
        resumeOffsets: resumeOffsets,
        sessionKey: sessionKey,
        onFirstByteSent: () {
          stallWatchdog?.cancel();
          session.stage = TransferStage.streaming;
          session.status = TransferStatus.transferring;
          _startSpeedMonitoring(session);
          _emitSession();
        },
      );

      // 7. Complete Session
      stallWatchdog?.cancel();
      session.stage = TransferStage.completed;
      session.status = TransferStatus.completed;
      session.endTime = DateTime.now();
      _stopSpeedMonitoring();
      _emitSession();

      final completePacket = ProtocolPacket.fromJson(PacketType.transferComplete, {
        'sessionId': sessionId,
      });
      await _sendControlPacket(activeControlConn, completePacket, flush: true);

      AppLogger.info('Transfer session $sessionId completed successfully! Total bytes: ${session.transferredBytes}');
    } catch (e, st) {
      stallWatchdog?.cancel();
      AppLogger.error('Transfer session $sessionId failed during stage [${session.stage.name}]', e, st);
      if (!watchdogFired) {
        session.status = _isCancelled ? TransferStatus.cancelled : TransferStatus.failed;
        session.stage = TransferStage.failed;
        session.errorMessage = e.toString();
        session.endTime = DateTime.now();
      }
      _stopSpeedMonitoring();
      _emitSession();
      rethrow;
    } finally {
      _outboundTransferBusy = false;
      stallWatchdog?.cancel();
      await ctrlSub?.cancel();
      _activeControlConn = null;
      _activeDataConnections = [];
      for (final dc in dataConnections) {
        if (dc != controlConn) {
          try { await dc.close(); } catch (err) { AppLogger.warning('Error closing data channel: $err'); }
        }
      }
      try { await controlConn?.close(); } catch (err) { AppLogger.warning('Error closing control channel: $err'); }
    }

    return session;
  }

  Future<void> _executeFileStreaming({
    required TransferSession session,
    required TransportConnection controlConn,
    required List<TransportConnection> dataConnections,
    required Map<String, int> resumeOffsets,
    required SecretKey sessionKey,
    required void Function() onFirstByteSent,
  }) async {
    int chunkSequence = 0;
    int channelIndex = 0;
    bool firstByteReported = false;

    for (int fileIdx = 0; fileIdx < session.manifest.files.length; fileIdx++) {
      final file = session.manifest.files[fileIdx];
      session.currentFileIndex = fileIdx;
      session.stage = TransferStage.streaming;
      session.fileStatuses[file.id] = FileTransferStatus.transferring;
      _emitSession();

      final localPath = file.localAbsolutePath;
      if (localPath == null || !await File(localPath).exists()) {
        throw Exception('Source file not found on sender: ${file.name} ($localPath)');
      }

      final startOffset = resumeOffsets[file.id] ?? 0;
      AppLogger.info('Streaming file ${file.name} (${file.size} bytes) starting at offset $startOffset...');

      String calculatedSha = '';

      // Range-parallel writing needs random access, which the receiver only
      // has for a fresh file. A resumed file is written sequentially from the
      // resume offset.
      if (file.size >= 8 * 1024 * 1024 && dataConnections.length > 1 && startOffset == 0) {
        // High-performance range-based parallel streaming across multiple sockets
        final numStreams = dataConnections.length;
        final remainingBytes = file.size - startOffset;
        final segmentSize = (remainingBytes / numStreams).ceil();

        // No extra full-file hash pass here: every chunk is already
        // authenticated by ChaCha20-Poly1305, and the receiver verifies against
        // the manifest hash when one was supplied. This used to read the whole
        // file a second time just to fill a field nobody checked.

        // Each worker streams its own byte range; counts are folded into the
        // session as they are sent.
        final workerFutures = <Future<void>>[];

        for (int sIdx = 0; sIdx < numStreams; sIdx++) {
          final streamIndex = sIdx;
          final conn = dataConnections[streamIndex];
          final rangeStart = startOffset + streamIndex * segmentSize;
          final rangeEnd = min(file.size, startOffset + (streamIndex + 1) * segmentSize);

          if (rangeStart >= rangeEnd) continue;

          workerFutures.add(() async {
            final raf = await File(localPath).open(mode: FileMode.read);
            await raf.setPosition(rangeStart);
            final buf = Uint8List(AppConstants.defaultChunkSize);
            int curr = rangeStart;

            try {
              while (curr < rangeEnd && !_isCancelled) {
                while (_isPaused && !_isCancelled) {
                  await Future.delayed(const Duration(milliseconds: 200));
                }
                if (_isCancelled) break;

                final toRead = min(rangeEnd - curr, buf.length);
                final bytesRead = await raf.readInto(buf, 0, toRead);
                if (bytesRead <= 0) break;

                final chunkData = Uint8List.sublistView(buf, 0, bytesRead);

                if (!firstByteReported) {
                  firstByteReported = true;
                  onFirstByteSent();
                }

                final Uint8List frame;
                if (requireEncryption) {
                  // Single monotonic session counter prevents nonce reuse across
                  // parallel streams and across multiple files in the same session.
                  final seq = chunkSequence++;
                  frame = await EncryptionService.encryptChunkFrame(
                    fileId: file.id,
                    offset: curr,
                    plaintext: chunkData,
                    secretKey: sessionKey,
                    sequenceNumber: seq,
                    isSender: true,
                  );
                } else {
                  frame = ProtocolPacket.encodeChunkFrame(
                    fileId: file.id,
                    offset: curr,
                    chunkData: chunkData,
                  );
                }

                await conn.sendData(frame);
                curr += bytesRead;

                // Count as we send. Every worker runs on this isolate, so the
                // increment cannot interleave with another worker's.
                session.transferredBytes += bytesRead;
                session.fileBytesTransferred[file.id] =
                    (session.fileBytesTransferred[file.id] ?? 0) + bytesRead;
              }
              await conn.flush();
            } finally {
              await raf.close();
            }
          }());
        }

        await Future.wait(workerFutures);

        if (_isCancelled) throw Exception('Transfer cancelled by user');

        AppLogger.info('Finished parallel streaming for ${file.name}');
      } else {
        // Resumed files are appended sequentially on the receiver, so always
        // stream them over a single TCP socket to preserve byte order.
        final seqConnections = startOffset > 0
            ? <TransportConnection>[controlConn]
            : dataConnections;
        final streamer = ChunkStreamer(
          filePath: localPath,
          chunkSize: AppConstants.defaultChunkSize,
          startOffset: startOffset,
        );

        try {
          await streamer.open();

          while (!streamer.isFinished) {
            if (_isCancelled) throw Exception('Transfer cancelled by user');
            while (_isPaused && !_isCancelled) {
              await Future.delayed(const Duration(milliseconds: 200));
            }
            if (_isCancelled) throw Exception('Transfer cancelled by user');

            final chunkResult = await streamer.readNextChunk();
            if (chunkResult == null) break;

            if (!firstByteReported) {
              firstByteReported = true;
              onFirstByteSent();
            }

            final Uint8List frame;

            if (requireEncryption) {
              frame = await EncryptionService.encryptChunkFrame(
                fileId: file.id,
                offset: chunkResult.offset,
                plaintext: chunkResult.data,
                secretKey: sessionKey,
                sequenceNumber: chunkSequence++,
                isSender: true,
              );
            } else {
              frame = ProtocolPacket.encodeChunkFrame(
                fileId: file.id,
                offset: chunkResult.offset,
                chunkData: chunkResult.data,
              );
            }

            final activeConn = seqConnections[channelIndex % seqConnections.length];
            channelIndex++;

            await activeConn.sendData(frame);

            session.transferredBytes += chunkResult.data.length;
            session.fileBytesTransferred[file.id] =
                (session.fileBytesTransferred[file.id] ?? 0) + chunkResult.data.length;
          }

          calculatedSha = streamer.finalizeSha256();
          AppLogger.info('Finished sending chunks for ${file.name}. SHA-256: $calculatedSha');
        } finally {
          await streamer.close();
        }
      }

      // Flush all data channels to guarantee all chunks reached the receiver
      for (final dc in dataConnections) {
        await dc.flush();
      }

      // Notify Receiver file is complete
      final completePacket = ProtocolPacket.fromJson(PacketType.fileComplete, {
        'fileId': file.id,
        'sha256': calculatedSha,
      });
      await _sendControlPacket(controlConn, completePacket, flush: true);

      // Dynamic timeout for file verification on receiver (e.g. 1.47 GB requires up to 120s on mobile storage)
      final verifyTimeoutSeconds = max(60, (file.size / (10 * 1024 * 1024)).ceil());
      AppLogger.info('Waiting up to ${verifyTimeoutSeconds}s for receiver integrity verification for ${file.name}...');
      final isLastFile = fileIdx == session.manifest.files.length - 1;
      session.fileStatuses[file.id] = FileTransferStatus.verifying;
      if (isLastFile) {
        session.stage = TransferStage.verifying;
      }
      _emitSession();

      final verifiedPacket = await _waitForPacket(
        controlConn,
        PacketType.fileVerified,
        timeout: Duration(seconds: verifyTimeoutSeconds),
      );

      final vfJson = verifiedPacket.asJson;
      final verified = vfJson['verified'] as bool? ?? false;
      if (!verified) {
        throw Exception('Integrity check failed on receiver for ${file.name}');
      }

      session.fileStatuses[file.id] = FileTransferStatus.completed;
      _emitSession();
      AppLogger.info('File verified successfully on receiver: ${file.name}');
    }

    // Every byte has been acknowledged: snap the counter so the sender's bar
    // does not sit at 90-something percent after the receiver is done.
    session.transferredBytes = session.totalBytes;
    for (final f in session.manifest.files) {
      session.fileBytesTransferred[f.id] = f.size;
    }
    _emitSession();
  }

  // =========================================================================
  // RECEIVER FLOW
  // =========================================================================

  Future<void> handleInboundConnection(TransportConnection connection) async {
    final decoder = PacketStreamDecoder();
    Future<void> chunkChain = Future<void>.value();
    AppLogger.info('Handling inbound connection: ${connection.id}');

    String? registeredStandbyPeerId;
    connection.incomingStream.listen((data) async {
      final packets = decoder.feed(data);
      for (final packet in packets) {
        if (packet.type == PacketType.reverseConnectAck) {
          final reqSessionId = packet.asJson['sessionId'] as String?;
          if (reqSessionId != null && _pendingReverseConnections.containsKey(reqSessionId)) {
            final completer = _pendingReverseConnections.remove(reqSessionId);
            if (completer != null && !completer.isCompleted) {
              AppLogger.info('Matched reverse connection from ${connection.id} for session $reqSessionId');
              completer.complete(connection);
              return;
            }
          }
        } else if (packet.type == PacketType.handshakeResponse) {
          try {
            final json = packet.asJson;
            final reqSessionId = json['sessionId'] as String?;
            if (json['isPong'] == true &&
                reqSessionId != null &&
                _pendingPingPongs.containsKey(reqSessionId)) {
              final completer = _pendingPingPongs.remove(reqSessionId);
              if (completer != null && !completer.isCompleted) {
                completer.complete(true);
              }
              await connection.close();
              return;
            }
          } catch (_) {}
        } else if (packet.type == PacketType.handshakeRequest) {
          await _handleInboundHandshake(connection, packet);
        } else if (packet.type == PacketType.encryptedChunkData) {
          chunkChain = chunkChain
              .then((_) => _handleEncryptedChunkReceived(packet))
              .catchError((e, st) {
            AppLogger.error('Encrypted chunk handling error on ${connection.id}', e, st);
            final s = _activeSession;
            if (s != null) {
              _failStalledSession(s, 'Encrypted chunk error: $e');
            }
            _forceCloseConnections([connection], _activeControlConn);
          });
        } else if (packet.type == PacketType.chunkData) {
          if (requireEncryption) {
            AppLogger.error('Rejected unencrypted chunk: OmdaShare requires end-to-end encryption');
            await connection.close();
            return;
          }
          chunkChain = chunkChain
              .then((_) => _handleUnencryptedChunkReceived(packet))
              .catchError((e, st) {
            AppLogger.error('Chunk handling error on ${connection.id}', e, st);
            final s = _activeSession;
            if (s != null) {
              _failStalledSession(s, 'Chunk write error: $e');
            }
            _forceCloseConnections([connection], _activeControlConn);
          });
        } else if (packet.type == PacketType.keepAlive) {
          final json = packet.asJson;
          final devId = json['deviceId'] as String?;
          if (devId != null && devId.isNotEmpty) {
            registeredStandbyPeerId = devId;
            registerStandbyConnection(devId, connection);
            AppLogger.info('Registered standby peer channel from $devId (${connection.id})');
          }
          final rawDevice = json['device'];
          if (rawDevice is Map<String, dynamic>) {
            try {
              var peer = DeviceInfo.fromJson(rawDevice);
              if (connection is LanSocketConnection) {
                final remoteIp = connection.remoteAddress.replaceFirst('::ffff:', '');
                if (remoteIp.isNotEmpty && remoteIp != '127.0.0.1') {
                  peer = peer.copyWith(
                    ipAddresses: [remoteIp, ...peer.ipAddresses.where((e) => e != remoteIp)],
                  );
                }
              }
              onPeerDiscovered?.call(peer);
            } catch (_) {}
          }
        } else if (packet.type == PacketType.speedTestRequest) {
          await _handleSpeedTestInbound(connection, packet);
        } else if (packet.type == PacketType.transferRequest) {
          // Someone scanned our QR and is asking us to send them files.
          try {
            final json = packet.asJson['device'] as Map<String, dynamic>?;
            if (json != null) {
              final requester = DeviceInfo.fromJson(json);
              AppLogger.info('Transfer request from ${requester.name} (${requester.ipAddresses})');
              onTransferRequested?.call(requester);
            }
          } catch (e) {
            AppLogger.warning('Malformed transferRequest: $e');
          }
        } else if (packet.type == PacketType.upgrade5GhzRequest) {
          Map<String, dynamic> respData = {'success': false, 'error': 'Not supported'};
          if (onUpgrade5GhzRequested != null) {
            try {
              respData = await onUpgrade5GhzRequested!();
            } catch (e) {
              respData = {'success': false, 'error': e.toString()};
            }
          }
          final respPkt = ProtocolPacket.fromJson(PacketType.upgrade5GhzResponse, respData);
          await connection.sendData(respPkt.toBytes());
          await connection.flush();
          await connection.close();
          break;
        } else if (packet.type == PacketType.pairRoomRequest) {
          await _handleInboundPairRoomRequest(connection, packet);
          break;
        } else if (packet.type == PacketType.pairRoomDisconnect) {
          final peerId = packet.asJson['peerId']?.toString() ?? '';
          if (peerId.isNotEmpty) {
            onPairRoomDisconnected?.call(peerId);
          }
          await connection.close();
          break;
        } else if (packet.type == PacketType.openReceiveQr) {
          onOpenReceiveQrRequested?.call();
          await connection.close();
          break;
        }
      }
    }, onError: (err, st) {
      AppLogger.error('Inbound connection stream error on ${connection.id}', err, st);
    }, onDone: () {
      if (registeredStandbyPeerId != null &&
          identical(_standbyPeerConnections[registeredStandbyPeerId], connection)) {
        _standbyPeerConnections.remove(registeredStandbyPeerId);
      }
      AppLogger.info('Inbound connection ${connection.id} closed');
    });
  }

  final Map<String, DateTime> _recentReverseSessions = {};
  final Set<String> _inFlightReverseSessions = {};

  /// Handles incoming reverse connection signal from peer (VPN/Proxy bypass channel)
  Future<void> handleReverseConnectSignal(ReverseConnectSignal signal) async {
    // 1. Handle reverse ping probe
    if (signal.isPing) {
      AppLogger.info('Handling reverse pairing ping probe for session ${signal.sessionId} from ${signal.senderDevice.name}');
      for (final ip in signal.senderIps) {
        Socket? socket;
        try {
          socket = await Socket.connect(ip, signal.senderPort, timeout: const Duration(seconds: 3));
          final pongResp = ProtocolPacket.fromJson(PacketType.handshakeResponse, {
            'accepted': true,
            'sessionId': signal.sessionId,
            'isPong': true,
            'isReverse': true,
          });
          socket.add(pongResp.toBytes());
          await socket.flush();
          AppLogger.info('Sent reverse pairing pong probe to $ip:${signal.senderPort}');
          return;
        } catch (_) {
        } finally {
          try { await socket?.close(); } catch (_) { socket?.destroy(); }
        }
      }
      return;
    }

    // 2. For file transfers: do not interrupt an existing active transfer
    if (hasActiveTransfer) {
      AppLogger.warning('Ignored ReverseConnectSignal for session ${signal.sessionId}: already in active transfer');
      return;
    }

    // 3. Deduplicate repeated UDP reverse-connect broadcasts for the same session
    if (_inFlightReverseSessions.contains(signal.sessionId)) {
      return;
    }
    final lastHandled = _recentReverseSessions[signal.sessionId];
    if (lastHandled != null &&
        DateTime.now().difference(lastHandled) < const Duration(seconds: 15)) {
      return;
    }

    _inFlightReverseSessions.add(signal.sessionId);
    _recentReverseSessions[signal.sessionId] = DateTime.now();
    _recentReverseSessions.removeWhere(
      (_, ts) => DateTime.now().difference(ts) > const Duration(minutes: 2),
    );

    AppLogger.info('Handling ReverseConnectSignal for session ${signal.sessionId} from ${signal.senderDevice.name} (${signal.senderIps}). Connecting outbound...');

    try {
      Socket? outboundSocket;
      String connectedIp = '';
      for (final ip in signal.senderIps) {
        try {
          AppLogger.info('Connecting outbound to sender at $ip:${signal.senderPort} for reverse transfer...');
          outboundSocket = await Socket.connect(ip, signal.senderPort, timeout: const Duration(seconds: 4));
          connectedIp = ip;
          break;
        } catch (e) {
          AppLogger.warning('Reverse outbound connect to $ip:${signal.senderPort} failed: $e');
        }
      }

      if (outboundSocket == null) {
        _recentReverseSessions.remove(signal.sessionId);
        AppLogger.error('Failed to establish reverse outbound TCP socket to ${signal.senderDevice.name} on all sender IPs');
        return;
      }

      final connId = 'reverse_outbound_${signal.sessionId}_$connectedIp';
      final connection = LanSocketConnection(connId, outboundSocket);
      AppLogger.info('Established reverse outbound socket $connId. Sending reverseConnectAck...');

      final ackPacket = ProtocolPacket.fromJson(PacketType.reverseConnectAck, {
        'sessionId': signal.sessionId,
        'receiverDevice': myDevice.toJson(),
      });
      try {
        await connection.sendData(ackPacket.toBytes());
        await connection.flush();
      } catch (e) {
        _recentReverseSessions.remove(signal.sessionId);
        AppLogger.warning('Failed sending reverseConnectAck on $connId: $e');
        await connection.close(force: true);
        return;
      }

      // Bind this outbound connection to our receiver listener
      handleInboundConnection(connection);
    } finally {
      _inFlightReverseSessions.remove(signal.sessionId);
    }
  }

  Future<void> _handleInboundHandshake(
    TransportConnection controlConn,
    ProtocolPacket handshakePacket,
  ) async {
    final hsJson = handshakePacket.asJson;
    final sessionId = hsJson['sessionId'] as String;
    var senderDevice = DeviceInfo.fromJson(hsJson['senderDevice'] as Map<String, dynamic>);

    // Ensure the sender's actual TCP remote IP on this direct link is known
    // so this receiver can initiate subsequent transfers back to the sender.
    if (controlConn is LanSocketConnection) {
      final remoteIp = controlConn.remoteAddress.replaceFirst('::ffff:', '');
      if (remoteIp.isNotEmpty && remoteIp != '127.0.0.1') {
        senderDevice = senderDevice.copyWith(
          ipAddresses: [remoteIp, ...senderDevice.ipAddresses.where((e) => e != remoteIp)],
        );
      }
    }
    final isPing = hsJson['isPing'] as bool? ?? false;

    // Handle lightweight ping / pairing probe
    if (isPing) {
      AppLogger.info('Received pairing ping probe from ${senderDevice.name}');
      try {
        final pongResp = ProtocolPacket.fromJson(PacketType.handshakeResponse, {
          'accepted': true,
          'sessionId': sessionId,
          'isPong': true,
        });
        await controlConn.sendData(pongResp.toBytes());
        await controlConn.flush();
      } finally {
        await controlConn.close();
      }
      return;
    }

    // Isolate encrypted clipboard/text beams entirely in local variables so an
    // incoming beam never clobbers an active file transfer's session state or key.
    if (hsJson['isClipboard'] == true) {
      try {
        final senderPublicKeyBase64 = hsJson['publicKey'] as String?;
        if (senderPublicKeyBase64 == null) {
          throw SecurityException('Clipboard handshake missing sender encryption public key');
        }
        final myKeyPair = await EncryptionService.generateKeyPair();
        final myPublicKeyBytes = await EncryptionService.getPublicKeyBytes(myKeyPair);
        final clipSessionKey = await EncryptionService.deriveSessionKey(
          myKeyPair: myKeyPair,
          peerPublicKeyBytes: base64Decode(senderPublicKeyBase64),
          sessionId: sessionId,
        );
        final hsResp = ProtocolPacket.fromJson(PacketType.handshakeResponse, {
          'accepted': true,
          'sessionId': sessionId,
          'publicKey': base64Encode(myPublicKeyBytes),
        });
        await controlConn.sendData(hsResp.toBytes());
        await controlConn.flush();

        final clipPacket = await _waitForPacket(
          controlConn,
          PacketType.clipboardText,
          timeout: const Duration(seconds: 15),
        );
        final encryptedBase64 = clipPacket.asJson['encryptedText'] as String?;
        if (encryptedBase64 == null || encryptedBase64.isEmpty) {
          throw Exception('Empty encrypted clipboard payload');
        }
        final plainBytes = await EncryptionService.decryptPayload(
          encryptedData: base64Decode(encryptedBase64),
          secretKey: clipSessionKey,
        );
        final text = utf8.decode(plainBytes);
        AppLogger.info('Received encrypted clipboard text (${text.length} chars) from ${senderDevice.name}');
        onClipboardTextReceived?.call(senderDevice, text);

        final ack = ProtocolPacket.fromJson(PacketType.handshakeResponse, {
          'accepted': true,
          'sessionId': sessionId,
        });
        await controlConn.sendData(ack.toBytes());
        await controlConn.flush();
      } catch (e, st) {
        AppLogger.error('Inbound clipboard beam failed from ${senderDevice.name}', e, st);
      } finally {
        try { await controlConn.close(); } catch (_) {}
      }
      return;
    }

    if (hasActiveTransfer) {
      AppLogger.warning(
        'Rejecting inbound file session $sessionId from ${senderDevice.name}: transfer already in progress',
      );
      try {
        final busyResp = ProtocolPacket.fromJson(PacketType.handshakeResponse, {
          'accepted': false,
          'sessionId': sessionId,
          'reason': 'Device is busy with another transfer',
        });
        await controlConn.sendData(busyResp.toBytes());
        await controlConn.flush();
      } finally {
        await controlConn.close();
      }
      return;
    }

    _inboundTransferBusy = true;
    _activeControlConn = controlConn;
    // Promote this socket out of the idle standby map so a replacement standby
    // connection from the peer can never close our active control channel.
    _standbyPeerConnections.removeWhere((_, conn) => identical(conn, controlConn));
    try {
      final senderPublicKeyBase64 = hsJson['publicKey'] as String?;
      if (requireEncryption && senderPublicKeyBase64 == null) {
        throw SecurityException('Handshake missing sender encryption public key');
      }

      final myKeyPair = await EncryptionService.generateKeyPair();
      final myPublicKeyBytes = await EncryptionService.getPublicKeyBytes(myKeyPair);

      SecretKey? sessionKey;
      String pin = '------';

      if (senderPublicKeyBase64 != null) {
        final senderPublicKeyBytes = base64Decode(senderPublicKeyBase64);
        sessionKey = await EncryptionService.deriveSessionKey(
          myKeyPair: myKeyPair,
          peerPublicKeyBytes: senderPublicKeyBytes,
          sessionId: sessionId,
        );
        pin = await EncryptionService.deriveVerificationPin(
          sessionKey: sessionKey,
          sessionId: sessionId,
        );
      }

      _activeSessionKey = sessionKey;
      AppLogger.info('Accepted handshake from ${senderDevice.name}. Derived PIN: $pin');

      // Send Handshake Response
      final hsResp = ProtocolPacket.fromJson(PacketType.handshakeResponse, {
        'accepted': true,
        'sessionId': sessionId,
        'publicKey': base64Encode(myPublicKeyBytes),
      });
      await _sendControlPacket(controlConn, hsResp, flush: true);

      // Wait for Manifest Request
      AppLogger.info('Waiting for manifestRequest from ${senderDevice.name}...');
      final manifestPacket = await _waitForPacket(
        controlConn,
        PacketType.manifestRequest,
        timeout: const Duration(seconds: 20),
      );

      final manifest = FileManifest.fromJson(manifestPacket.asJson);
      AppLogger.info('Received manifest: ${manifest.totalFiles} files (${manifest.totalBytes} bytes) from ${senderDevice.name}');

      // Verification / Approval Prompt
      bool accepted = false;
      if ((autoAcceptTrusted && trustedDeviceIds.contains(senderDevice.id)) ||
          activePairedPeerId == senderDevice.id) {
        accepted = true;
        AppLogger.info('Auto-accepting transfer from paired/trusted device: ${senderDevice.name}');
      } else if (onApprovalRequired != null) {
        AppLogger.info('Triggering approval prompt for ${senderDevice.name} (PIN: $pin)...');
        accepted = await onApprovalRequired!(manifest);
        AppLogger.info('User approval decision: $accepted');
      } else {
        accepted = true;
      }

      if (!accepted) {
        AppLogger.info('Rejecting transfer session $sessionId');
        final rejectPacket = ProtocolPacket.fromJson(PacketType.manifestResponse, {
          'accepted': false,
          'reason': 'Rejected by user',
        });
        await controlConn.sendData(rejectPacket.toBytes());
        await controlConn.flush();
        await controlConn.close();
        return;
      }

      // Negotiate Resume Offsets
      _activeReceivers.clear();
      _activeResumeOffsets.clear();

      // Resolve every destination exactly once: a resumed transfer must reuse
      // the same path, and two files with the same name must not collide.
      final destinationPaths = <String, String>{};
      final reserved = <String>{};

      for (final file in manifest.files) {
        destinationPaths[file.id] = _buildDestinationPath(file, reserved);
      }

      for (final file in manifest.files) {
        final destPath = destinationPaths[file.id]!;
        final receiver = ChunkReceiver(
          destinationPath: destPath,
          expectedSize: file.size,
          expectedSha256: file.sha256,
        );
        final offset = await receiver.checkResumeOffset();
        // The file handle is opened on the first chunk (or at finalize for a
        // zero-byte file) so a 1000-file batch does not exhaust file handles.
        _activeReceivers[file.id] = receiver;
        _activeResumeOffsets[file.id] = offset;
      }

      final session = TransferSession(
        sessionId: sessionId,
        peerDevice: senderDevice,
        isSender: false,
        manifest: manifest,
        connectionType: transport.type,
        activeEndpoint: controlConn is LanSocketConnection
            ? controlConn.remoteAddress.replaceFirst('::ffff:', '')
            : '',
        status: TransferStatus.transferring,
        stage: TransferStage.streaming,
        startTime: DateTime.now(),
      );

      int totalResumed = 0;
      for (final file in manifest.files) {
        final off = _activeResumeOffsets[file.id] ?? 0;
        session.fileBytesTransferred[file.id] = off;
        totalResumed += off;
        session.fileLocalPaths[file.id] = destinationPaths[file.id]!;
      }
      session.transferredBytes = totalResumed;

      _isCancelled = false;
      _isPaused = false;
      _activeSession = session;
      _startSpeedMonitoring(session, controlConn);
      _emitSession();

      // Reply Manifest Response with resume offsets
      final manifestResponsePacket = ProtocolPacket.fromJson(PacketType.manifestResponse, {
        'accepted': true,
        'resumeOffsets': _activeResumeOffsets,
      });
      await _sendControlPacket(controlConn, manifestResponsePacket, flush: true);
      AppLogger.info('Sent accepted manifestResponse with resume offsets to ${senderDevice.name}');

      // Listen for Control Events
      await _listenControlEvents(session, controlConn);
    } catch (e, st) {
      AppLogger.error('Inbound handshake error for session $sessionId', e, st);
    } finally {
      if (identical(_activeControlConn, controlConn)) {
        _activeControlConn = null;
      }
      _activeSessionKey = null;
      _inboundTransferBusy = false;
      try {
        await controlConn.close();
      } catch (_) {}
    }
  }

  Future<void> _handleEncryptedChunkReceived(ProtocolPacket packet) async {
    final encChunk = ProtocolPacket.decodeEncryptedChunkPayload(packet.payload);
    final receiver = _activeReceivers[encChunk.fileId];

    if (receiver != null && _activeSession != null && _activeSessionKey != null) {
      if (_activeSession!.fileStatuses[encChunk.fileId] != FileTransferStatus.transferring) {
        _activeSession!.fileStatuses[encChunk.fileId] = FileTransferStatus.transferring;
        _emitSession();
      }
      if (_activeSession!.stage != TransferStage.streaming) {
        _activeSession!.stage = TransferStage.streaming;
        _emitSession();
      }

      final decryptedData = await EncryptionService.decryptPayload(
        encryptedData: encChunk.encryptedData,
        secretKey: _activeSessionKey!,
      );

      await receiver.writeChunk(offset: encChunk.offset, data: decryptedData);

      _activeSession!.transferredBytes += decryptedData.length;
      _activeSession!.fileBytesTransferred[encChunk.fileId] =
          (_activeSession!.fileBytesTransferred[encChunk.fileId] ?? 0) + decryptedData.length;
    }
  }

  Future<void> _handleUnencryptedChunkReceived(ProtocolPacket packet) async {
    final chunk = ProtocolPacket.decodeChunkPayload(packet.payload);
    final receiver = _activeReceivers[chunk.fileId];
    if (receiver != null && _activeSession != null) {
      if (_activeSession!.fileStatuses[chunk.fileId] != FileTransferStatus.transferring) {
        _activeSession!.fileStatuses[chunk.fileId] = FileTransferStatus.transferring;
        _emitSession();
      }
      if (_activeSession!.stage != TransferStage.streaming) {
        _activeSession!.stage = TransferStage.streaming;
        _emitSession();
      }

      await receiver.writeChunk(offset: chunk.offset, data: chunk.data);

      _activeSession!.transferredBytes += chunk.data.length;
      _activeSession!.fileBytesTransferred[chunk.fileId] =
          (_activeSession!.fileBytesTransferred[chunk.fileId] ?? 0) + chunk.data.length;
    }
  }

  Future<void> _listenControlEvents(
    TransferSession session,
    TransportConnection controlConn,
  ) async {
    _activeControlConn = controlConn;
    final decoder = PacketStreamDecoder();
    final completer = Completer<void>();
    Future<void> ctrlChain = Future<void>.value();
    StreamSubscription? sub;

    sub = controlConn.incomingStream.listen((data) {
      final packets = decoder.feed(data);
      for (final packet in packets) {
        ctrlChain = ctrlChain.then((_) async {
          if (packet.type == PacketType.fileComplete) {
            final fcJson = packet.asJson;
            final fileId = fcJson['fileId'] as String?;
            final senderSha = fcJson['sha256'] as String?;
            if (fileId == null) return;

            final receiver = _activeReceivers[fileId];
            final resumeOff = _activeResumeOffsets[fileId] ?? 0;
            bool verified = false;
            if (receiver != null) {
              final allFilesStreamed = session.manifest.files.every(
                (f) => f.id == fileId || session.fileStatuses[f.id] == FileTransferStatus.completed,
              );
              session.fileStatuses[fileId] = FileTransferStatus.verifying;
              if (allFilesStreamed) {
                session.stage = TransferStage.verifying;
              }
              _emitSession();

              AppLogger.info('Finalizing and verifying integrity for $fileId...');
              // Only trust sender's incremental SHA-256 on non-resumed sequential transfers.
              verified = await receiver.finalizeFile(
                sha256Override: resumeOff == 0 ? senderSha : null,
              );
              session.fileStatuses[fileId] =
                  verified ? FileTransferStatus.completed : FileTransferStatus.failed;
              if (!allFilesStreamed && session.status == TransferStatus.transferring) {
                session.stage = TransferStage.streaming;
              }
              _emitSession();
            }

            final vfPacket = ProtocolPacket.fromJson(PacketType.fileVerified, {
              'fileId': fileId,
              'verified': verified,
            });
            // The sender may already have closed the session; a failed reply
            // must not throw out of the stream listener.
            if (controlConn.isConnected) {
              try {
                await _sendControlPacket(controlConn, vfPacket, flush: true);
                AppLogger.info('Sent fileVerified ($verified) for $fileId');
              } catch (e) {
                AppLogger.warning('Could not send fileVerified for $fileId: $e');
              }
            }
          } else if (packet.type == PacketType.transferComplete) {
            session.status = TransferStatus.completed;
            session.stage = TransferStage.completed;
            session.endTime = DateTime.now();
            _stopSpeedMonitoring();
            _emitSession();
            if (!completer.isCompleted) completer.complete();
          } else if (packet.type == PacketType.pauseTransfer) {
            _isPaused = true;
            session.status = TransferStatus.paused;
            _emitSession();
          } else if (packet.type == PacketType.resumeTransfer) {
            _isPaused = false;
            session.status = TransferStatus.transferring;
            _emitSession();
          } else if (packet.type == PacketType.cancelTransfer) {
            _isCancelled = true;
            _isPaused = false;
            session.status = TransferStatus.cancelled;
            session.stage = TransferStage.failed;
            session.errorMessage = 'PEER_CANCELLED';
            session.endTime = DateTime.now();
            _stopSpeedMonitoring();
            _emitSession();
            if (!completer.isCompleted) completer.complete();
          }
        }).catchError((e, st) {
          AppLogger.error('Control packet processing error', e, st);
        });
      }
    }, onError: (err, st) {
      AppLogger.error('Control events stream error', err, st);
      if (!completer.isCompleted) completer.complete();
    }, onDone: () {
      // The peer closed the control channel. Unless it told us it finished,
      // the transfer was cut off — never leave the screen spinning forever.
      AppLogger.info('Control connection closed by peer');
      if (session.status != TransferStatus.completed &&
          session.status != TransferStatus.cancelled &&
          session.status != TransferStatus.failed) {
        _failStalledSession(
          session,
          session.isSender
              ? 'Connection lost — the other device stopped responding'
              : 'Connection lost — the sender stopped responding',
        );
      }
      if (!completer.isCompleted) completer.complete();
    });

    try {
      await completer.future;
    } finally {
      _activeControlConn = null;
      await sub.cancel();
      for (final r in _activeReceivers.values) {
        await r.abort();
      }
      _activeReceivers.clear();
      _activeResumeOffsets.clear();
      _activeSessionKey = null;
    }
  }

  /// Path to write [file] to, keeping an existing file untouched.
  ///
  /// [reserved] holds the names already handed out for this session so two
  /// incoming files with the same name become `name (1).ext`, `name (2).ext`.
  /// A `name.part` left over from an interrupted transfer is not renamed, so
  /// the resume offset still applies.
  String _buildDestinationPath(FileMetadata file, Set<String> reserved) {
    final normalizedSaveDir = p.normalize(p.absolute(saveDirectory));
    final safeName = _sanitizeFileName(file.name);

    String base;
    if (file.relativePath.isNotEmpty) {
      // Normalize Windows backslashes before splitting and reject traversal segments
      final parts = file.relativePath
          .replaceAll('\\', '/')
          .split('/')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty && s != '..' && s != '.')
          .map(_sanitizeFileName)
          .where((s) => s.isNotEmpty && s != '..' && s != '.')
          .toList();
      if (parts.isNotEmpty) {
        final joined = p.normalize(p.joinAll([normalizedSaveDir, ...parts]));
        base = p.isWithin(normalizedSaveDir, joined)
            ? joined
            : p.normalize(p.join(normalizedSaveDir, safeName));
      } else {
        base = p.normalize(p.join(normalizedSaveDir, safeName));
      }
    } else {
      base = p.normalize(p.join(normalizedSaveDir, safeName));
    }

    final dir = p.dirname(base);
    final ext = p.extension(base);
    final stem = p.basenameWithoutExtension(base);

    var candidate = base;
    var n = 1;
    while (reserved.contains(candidate) || File(candidate).existsSync()) {
      candidate = p.normalize(p.join(dir, '$stem ($n)$ext'));
      n++;
    }
    if (!p.isWithin(normalizedSaveDir, candidate)) {
      candidate = p.normalize(p.join(normalizedSaveDir, safeName));
      n = 1;
      while (reserved.contains(candidate) || File(candidate).existsSync()) {
        candidate = p.normalize(
          p.join(normalizedSaveDir, '${p.basenameWithoutExtension(safeName)} ($n)${p.extension(safeName)}'),
        );
        n++;
      }
    }
    reserved.add(candidate);
    return candidate;
  }

  /// Keeps a received file name inside the save directory.
  String _sanitizeFileName(String name) {
    var out = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    if (out.isEmpty || out == '.' || out == '..') out = 'file';
    return out;
  }

  Future<ProtocolPacket> _waitForPacket(
    TransportConnection conn,
    PacketType expectedType, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final completer = Completer<ProtocolPacket>();
    final decoder = PacketStreamDecoder();
    StreamSubscription? sub;

    sub = conn.incomingStream.listen((data) {
      final packets = decoder.feed(data);
      for (final p in packets) {
        if (p.type == expectedType) {
          if (!completer.isCompleted) {
            completer.complete(p);
          }
        }
      }
    }, onError: (err) {
      if (!completer.isCompleted) completer.completeError(err);
    }, onDone: () {
      if (!completer.isCompleted) {
        completer.completeError(
          SocketException('Connection closed before receiving ${expectedType.name}'),
        );
      }
    });

    try {
      return await completer.future.timeout(
        timeout,
        onTimeout: () => throw TimeoutException('Timed out waiting for packet: ${expectedType.name}'),
      );
    } finally {
      await sub.cancel();
    }
  }

  void _startSpeedMonitoring(TransferSession session, [TransportConnection? controlConn]) {
    _speedCalculator.reset(session.transferredBytes);
    _speedCalculator.recordBytes(session.transferredBytes);
    _watchdogBytes = -1;
    _watchdogTicks = 0;

    _speedTimer?.cancel();
    _speedTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_activeSession == null) return;
      _speedCalculator.recordBytes(_activeSession!.transferredBytes);
      final speed = _speedCalculator.currentSpeedBytesPerSec;
      final eta = _speedCalculator.calculateEtaSeconds(
        _activeSession!.totalBytes - _activeSession!.transferredBytes,
      );

      _activeSession!.currentSpeedBytesPerSec = speed;
      _activeSession!.etaSeconds = eta;

      // A live transfer always moves bytes. If nothing moves for 30 seconds
      // while we are still mid-transfer (and not hashing a file), the link is
      // dead even though TCP has not reported it yet, so fail instead of spinning.
      final s = _activeSession!;
      final isVerifying = s.stage == TransferStage.verifying ||
          s.fileStatuses.values.any((st) => st == FileTransferStatus.verifying);
      if (s.status == TransferStatus.transferring &&
          s.progress < 0.999 &&
          !isVerifying) {
        if (s.transferredBytes == _watchdogBytes) {
          _watchdogTicks++;
          if (_watchdogTicks >= 60) {
            _failStalledSession(s, 'Connection stalled — no data for 30 seconds');
            return;
          }
        } else {
          _watchdogBytes = s.transferredBytes;
          _watchdogTicks = 0;
        }
      } else if (isVerifying) {
        _watchdogTicks = 0;
      }

      _emitSession();

      // If receiver, report progress back to sender so sender transfer screen mirrors exact progress
      if (!s.isSender &&
          s.status == TransferStatus.transferring &&
          controlConn != null &&
          controlConn.isConnected &&
          !_progressSendInFlight) {
        _progressSendInFlight = true;
        final progressPacket = ProtocolPacket.fromJson(PacketType.transferProgress, {
          'transferredBytes': s.transferredBytes,
          'currentSpeed': speed,
          'etaSeconds': eta,
          'fileBytes': s.fileBytesTransferred,
        });
        unawaited(
          _sendControlPacket(controlConn, progressPacket)
              .catchError((_) {})
              .whenComplete(() => _progressSendInFlight = false),
        );
      }
    });
  }

  Future<void> _sendControlPacket(
    TransportConnection conn,
    ProtocolPacket packet, {
    bool flush = false,
  }) {
    final bytes = packet.toBytes();
    final future = _controlWriteChain.catchError((_) {}).then((_) async {
      if (!conn.isConnected) return;
      await conn.sendData(bytes);
      if (flush && conn.isConnected) {
        await conn.flush();
      }
    });
    _controlWriteChain = future.catchError((_) {});
    return future;
  }

  void _forceCloseConnections(
    Iterable<TransportConnection> dataConnections,
    TransportConnection? controlConn,
  ) {
    final connsToClose = List<TransportConnection>.from(dataConnections);
    for (final dc in connsToClose) {
      unawaited(
        (dc is LanSocketConnection ? dc.close(force: true) : dc.close())
            .catchError((_) {}),
      );
    }
    if (controlConn != null && !connsToClose.contains(controlConn)) {
      unawaited(
        (controlConn is LanSocketConnection
                ? controlConn.close(force: true)
                : controlConn.close())
            .catchError((_) {}),
      );
    }
  }

  /// Moves the running session into a terminal failed state exactly once.
  void _failStalledSession(TransferSession session, String message) {
    if (session.status == TransferStatus.completed ||
        session.status == TransferStatus.failed ||
        session.status == TransferStatus.cancelled) {
      return;
    }
    AppLogger.error('Transfer failed: $message');
    session.status = TransferStatus.failed;
    session.stage = TransferStage.failed;
    session.errorMessage = message;
    session.endTime = DateTime.now();
    _isCancelled = true;
    _isPaused = false;
    _stopSpeedMonitoring();
    _emitSession();
    _forceCloseConnections(_activeDataConnections, _activeControlConn);
    for (final r in _activeReceivers.values) {
      r.abort();
    }
  }

  void _stopSpeedMonitoring() {
    _speedTimer?.cancel();
    _speedTimer = null;
    _progressSendInFlight = false;
    _speedCalculator.reset();
  }

  Future<void> pauseTransfer() async {
    _isPaused = true;
    if (_activeSession != null) {
      _activeSession!.status = TransferStatus.paused;
      _emitSession();
    }
    final ctrl = _activeControlConn;
    if (ctrl != null && ctrl.isConnected) {
      try {
        final pkt = ProtocolPacket.fromJson(PacketType.pauseTransfer, {});
        await _sendControlPacket(ctrl, pkt);
      } catch (_) {}
    }
  }

  Future<void> resumeTransfer() async {
    _isPaused = false;
    if (_activeSession != null) {
      _activeSession!.status = TransferStatus.transferring;
      _emitSession();
    }
    final ctrl = _activeControlConn;
    if (ctrl != null && ctrl.isConnected) {
      try {
        final pkt = ProtocolPacket.fromJson(PacketType.resumeTransfer, {});
        await _sendControlPacket(ctrl, pkt);
      } catch (_) {}
    }
  }

  Future<void> cancelTransfer([String reason = 'Cancelled by user']) async {
    _isCancelled = true;
    _isPaused = false;
    _stopSpeedMonitoring();
    if (_activeSession != null) {
      _activeSession!.status = TransferStatus.cancelled;
      _activeSession!.stage = TransferStage.failed;
      _activeSession!.errorMessage = reason;
      _emitSession();
    }
    final ctrl = _activeControlConn;
    if (ctrl != null && ctrl.isConnected) {
      try {
        final pkt = ProtocolPacket.fromJson(PacketType.cancelTransfer, {'reason': reason});
        await _sendControlPacket(ctrl, pkt, flush: true)
            .timeout(const Duration(milliseconds: 500));
      } catch (_) {}
    }
    // Force-close active data sockets immediately so blocked sendData/flush
    // calls unblock right away instead of stalling until kernel buffers drain.
    _forceCloseConnections(_activeDataConnections, _activeControlConn);
  }

  void _emitSession() {
    if (_activeSession != null && !_sessionStreamController.isClosed) {
      _sessionStreamController.add(_activeSession!);
    }
  }

  /// Performs a pure raw TCP link speed test (no encryption, no hashing, no disk I/O)
  /// for [durationSeconds] and returns throughput in MB/s.
  Future<double> runLinkSpeedTest({
    required DeviceInfo targetDevice,
    int durationSeconds = 10,
  }) async {
    AppLogger.info('Starting raw TCP link speed test to ${targetDevice.name} for ${durationSeconds}s...');
    final conn = await transport.connect(targetDevice: targetDevice);

    try {
      final reqPkt = ProtocolPacket.fromJson(PacketType.speedTestRequest, {
        'durationSeconds': durationSeconds,
      });
      await conn.sendData(reqPkt.toBytes());
      await conn.flush();

      // Allocate 1MB raw memory buffer
      final rawBuf = Uint8List(1024 * 1024);
      for (int i = 0; i < rawBuf.length; i += 1024) {
        rawBuf[i] = 0xAA;
      }

      final sw = Stopwatch()..start();
      int totalSent = 0;
      final deadline = DateTime.now().add(Duration(seconds: durationSeconds));

      while (DateTime.now().isBefore(deadline)) {
        await conn.sendData(rawBuf);
        totalSent += rawBuf.length;
      }
      await conn.flush();
      sw.stop();

      final elapsedSec = sw.elapsedMilliseconds / 1000.0;
      final speedMbSec = (totalSent / (1024 * 1024)) / (elapsedSec > 0 ? elapsedSec : 1.0);
      AppLogger.info('Raw TCP link speed test to ${targetDevice.name} result: ${speedMbSec.toStringAsFixed(1)} MB/s');
      return speedMbSec;
    } finally {
      await conn.close();
    }
  }

  Future<void> _handleSpeedTestInbound(TransportConnection connection, ProtocolPacket packet) async {
    final json = packet.asJson;
    final rawDuration = (json['durationSeconds'] as num?)?.toInt() ?? 10;
    final durationSeconds = rawDuration.clamp(1, 60);
    AppLogger.info('Accepted inbound link speed test for ${durationSeconds}s from ${connection.id}');

    int totalBytes = 0;
    final sw = Stopwatch()..start();
    final completer = Completer<void>();
    Timer? timeoutTimer;
    StreamSubscription<Uint8List>? sub;

    try {
      sub = connection.incomingStream.listen(
        (data) {
          totalBytes += data.length;
        },
        onError: (err) {
          AppLogger.warning('Inbound link speed test error on ${connection.id}: $err');
          if (!completer.isCompleted) completer.complete();
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
      );

      timeoutTimer = Timer(Duration(seconds: durationSeconds + 3), () {
        if (!completer.isCompleted) completer.complete();
      });

      await completer.future;
    } finally {
      timeoutTimer?.cancel();
      sw.stop();
      await sub?.cancel();
      try {
        await connection.close();
      } catch (_) {}
    }

    final elapsedSec = sw.elapsedMilliseconds / 1000.0;
    final speedMbSec = (totalBytes / (1024 * 1024)) / (elapsedSec > 0 ? elapsedSec : 1.0);
    AppLogger.info('Inbound link speed test completed: ${speedMbSec.toStringAsFixed(1)} MB/s ($totalBytes bytes)');
  }

  /// Best-effort signal asking [targetDevice] to open its Receive QR screen.
  Future<void> sendOpenReceiveQr(DeviceInfo targetDevice) async {
    try {
      final conn = await transport
          .connect(targetDevice: targetDevice)
          .timeout(const Duration(seconds: 2));
      try {
        final pkt = ProtocolPacket.fromJson(PacketType.openReceiveQr, {});
        await conn.sendData(pkt.toBytes());
        await conn.flush();
      } finally {
        await conn.close();
      }
    } catch (_) {}
  }

  /// Drops any pre-connected standby socket for [peerId] (e.g., after
  /// switching networks to a 5GHz Wi-Fi Direct group so new streams use the
  /// upgraded link instead of the old 2.4GHz LAN socket).
  void dropStandbyConnection(String peerId) {
    final conn = _standbyPeerConnections.remove(peerId);
    if (conn != null) {
      try {
        conn.close();
      } catch (_) {}
    }
  }

  /// Force-closes standby sockets bound to ephemeral Wi-Fi Direct / Hotspot
  /// subnets before tearing down the interface so no abort errors occur.
  void closeDirectStandbyConnections() {
    final toRemove = <String>[];
    _standbyPeerConnections.forEach((peerId, conn) {
      if (conn is LanSocketConnection) {
        final ip = conn.remoteAddress.replaceFirst('::ffff:', '');
        if (ip.startsWith('192.168.49.') ||
            ip.startsWith('192.168.43.') ||
            ip.startsWith('192.168.137.')) {
          toRemove.add(peerId);
        }
      }
    });
    for (final id in toRemove) {
      final conn = _standbyPeerConnections.remove(id);
      if (conn is LanSocketConnection) {
        unawaited(conn.close(force: true).catchError((_) {}));
      } else {
        conn?.close();
      }
    }
  }

  /// Sends a two-way paired room request with [code] to [targetDevice].
  /// Returns the receiver's [DeviceInfo] if accepted, or `null` if rejected/cancelled.
  Future<DeviceInfo?> requestPairRoom({
    required DeviceInfo targetDevice,
    required String code,
    String? localIp,
    void Function(VoidCallback cancel)? onCancelHandle,
  }) async {
    bool cancelled = false;
    TransportConnection? conn;
    onCancelHandle?.call(() {
      cancelled = true;
      final activeConn = conn;
      if (activeConn != null) {
        unawaited(
          (activeConn is LanSocketConnection
                  ? activeConn.close(force: true)
                  : activeConn.close())
              .catchError((_) {}),
        );
      }
    });

    try {
      conn = await transport.connect(targetDevice: targetDevice);
      if (cancelled) {
        await conn.close();
        return null;
      }

      final advertisedIps = <String>[
        if (localIp != null && localIp.isNotEmpty) localIp,
        ...myDevice.ipAddresses.where((ip) => ip != localIp),
      ];
      final reqDevice = myDevice.copyWith(ipAddresses: advertisedIps);
      final req = ProtocolPacket.fromJson(PacketType.pairRoomRequest, {
        'device': reqDevice.toJson(),
        'code': code,
        if (localIp != null && localIp.isNotEmpty) 'localIp': localIp,
      });
      await conn.sendData(req.toBytes());
      await conn.flush();

      final resp = await _waitForPacket(
        conn,
        PacketType.pairRoomResponse,
        timeout: const Duration(seconds: 45),
      );
      if (cancelled) return null;
      final json = resp.asJson;
      if (json['accepted'] != true) return null;
      final respDeviceJson = json['device'] as Map<String, dynamic>?;
      if (respDeviceJson != null) {
        var peer = DeviceInfo.fromJson(respDeviceJson);
        if (conn is LanSocketConnection) {
          final remoteIp = conn.remoteAddress.replaceFirst('::ffff:', '');
          if (remoteIp.isNotEmpty && remoteIp != '127.0.0.1') {
            peer = peer.copyWith(
              ipAddresses: [remoteIp, ...peer.ipAddresses.where((e) => e != remoteIp)],
            );
          }
        }
        return peer;
      }
      return targetDevice;
    } catch (e) {
      AppLogger.warning('requestPairRoom failed/cancelled: $e');
      return null;
    } finally {
      try {
        await conn?.close();
      } catch (_) {}
    }
  }

  /// Best-effort notification to [targetDevice] that we left the paired room.
  Future<void> sendPairRoomDisconnect(DeviceInfo targetDevice) async {
    try {
      final conn = await transport
          .connect(targetDevice: targetDevice)
          .timeout(const Duration(seconds: 2));
      try {
        final pkt = ProtocolPacket.fromJson(PacketType.pairRoomDisconnect, {
          'peerId': myDevice.id,
        });
        await conn.sendData(pkt.toBytes());
        await conn.flush();
      } finally {
        await conn.close();
      }
    } catch (_) {}
  }

  Future<void> _handleInboundPairRoomRequest(
    TransportConnection connection,
    ProtocolPacket packet,
  ) async {
    try {
      final json = packet.asJson;
      final deviceJson = json['device'] as Map<String, dynamic>?;
      final code = json['code']?.toString() ?? '------';
      if (deviceJson == null) {
        await connection.close();
        return;
      }
      var requester = DeviceInfo.fromJson(deviceJson);
      final explicitLocalIp = json['localIp']?.toString();
      final socketRemoteIp = connection is LanSocketConnection
          ? connection.remoteAddress.replaceFirst('::ffff:', '')
          : null;
      final preferredIp = (explicitLocalIp != null && explicitLocalIp.isNotEmpty)
          ? explicitLocalIp
          : socketRemoteIp;
      if (preferredIp != null &&
          preferredIp.isNotEmpty &&
          preferredIp != '127.0.0.1') {
        requester = requester.copyWith(
          ipAddresses: [
            preferredIp,
            ...requester.ipAddresses.where((e) => e != preferredIp),
          ],
        );
      }

      bool accepted = false;
      if (onPairRoomRequested != null) {
        accepted = await onPairRoomRequested!(requester, code);
      }

      final resp = ProtocolPacket.fromJson(PacketType.pairRoomResponse, {
        'accepted': accepted,
        'device': myDevice.toJson(),
      });
      await connection.sendData(resp.toBytes());
      await connection.flush();
      await connection.close();

      if (accepted) {
        onPairRoomEstablished?.call(requester);
      }
    } catch (e) {
      AppLogger.warning('Inbound pairRoomRequest aborted/failed: $e');
      try {
        await connection.close();
      } catch (_) {}
    }
  }

  /// Requests [targetDevice] (over current LAN) to open a 5GHz Wi-Fi Direct group
  /// and return its connection credentials.
  Future<Map<String, dynamic>> request5GhzUpgrade(DeviceInfo targetDevice) async {
    final conn = await transport.connect(
      targetDevice: targetDevice,
    );
    try {
      final req = ProtocolPacket.fromJson(PacketType.upgrade5GhzRequest, {});
      await conn.sendData(req.toBytes());
      await conn.flush();

      final resp = await _waitForPacket(
        conn,
        PacketType.upgrade5GhzResponse,
        timeout: const Duration(seconds: 15),
      );
      return resp.asJson;
    } finally {
      try {
        await conn.close();
      } catch (_) {}
    }
  }
}
