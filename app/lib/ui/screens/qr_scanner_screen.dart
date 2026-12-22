import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:zxing2/qrcode.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/utils.dart';
import '../../domain/models/device_info.dart';
import '../../transports/lan/hotspot_connector.dart';
import '../dialogs/smart_5ghz_upgrade_dialog.dart';
import '../widgets/app_ui.dart';
import 'transfer_screen.dart';

/// Full-screen QR code scanner for the Sender on mobile,
/// and a clean Nearby + QR Image Upload + Hotspot/IP connect screen on Desktop.
class QrScannerScreen extends StatefulWidget {
  final TransferController controller;

  /// When true (paired-room QR flow), scanning connects to the peer's
  /// network and pops returning the [HotspotConnectResult] instead of pushing
  /// [TransferScreen].
  final bool returnPayloadOnly;

  const QrScannerScreen({
    super.key,
    required this.controller,
    this.returnPayloadOnly = false,
  });

  /// Parses a raw QR JSON string if it matches a supported OmdaShare payload type.
  static Map<String, dynamic>? tryParseQrPayload(String raw) {
    try {
      final data = jsonDecode(raw.trim()) as Map<String, dynamic>;
      final type = data['type']?.toString();
      if (type == 'omda_p2p_group' ||
          type == 'omda_hotspot' ||
          type == 'omdashare_peer') {
        return data;
      }
    } catch (_) {}
    return null;
  }

  /// Decodes an image file at [path] looking for an OmdaShare QR code payload.
  /// Returns `null` if decoding fails or no valid OmdaShare QR code was found.
  static Future<Map<String, dynamic>?> decodeQrPayloadFromFile(
    String path,
  ) async {
    final bytes = await File(path).readAsBytes();
    final decodedImg = img.decodeImage(bytes);
    if (decodedImg == null) return null;

    final rgba = decodedImg.convert(numChannels: 4);
    final pixels = Int32List(rgba.width * rgba.height);
    final rawBytes = rgba.toUint8List();
    for (int i = 0, p = 0; i < pixels.length; i++, p += 4) {
      final r = rawBytes[p];
      final g = rawBytes[p + 1];
      final b = rawBytes[p + 2];
      final a = rawBytes[p + 3];
      pixels[i] = (a << 24) | (r << 16) | (g << 8) | b;
    }

    final source = RGBLuminanceSource(rgba.width, rgba.height, pixels);
    final bitmap = BinaryBitmap(HybridBinarizer(source));
    final result = QRCodeReader().decode(bitmap);
    return tryParseQrPayload(result.text);
  }

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen>
    with SingleTickerProviderStateMixin {
  MobileScannerController? _scannerController;
  AnimationController? _animController;

  bool _isProcessing = false;
  String _statusMessage = '';
  bool _torchActive = false;

  // Desktop manual/fallback controllers
  final _ipController = TextEditingController();
  final _ssidController = TextEditingController();
  final _passController = TextEditingController();
  final _jsonController = TextEditingController();
  int _desktopModeIndex = 0; // 0: Nearby/Upload, 1: Mobile Wi-Fi, 2: Manual IP/Code

  bool get _hasCameraScanner => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    if (_hasCameraScanner) {
      _scannerController = MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        facing: CameraFacing.back,
        torchEnabled: false,
      );
      _animController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1800),
      )..repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _animController?.dispose();
    _scannerController?.dispose();
    _ipController.dispose();
    _ssidController.dispose();
    _passController.dispose();
    _jsonController.dispose();
    super.dispose();
  }

  Future<void> _handleBarcodeDetected(BarcodeCapture capture) async {
    if (_isProcessing) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      if (await _tryProcessRawQrPayload(raw)) {
        break;
      }
    }
  }

  Future<bool> _tryProcessRawQrPayload(String raw) async {
    final data = QrScannerScreen.tryParseQrPayload(raw);
    if (data == null) return false;
    await _connectAndSendFromPayload(data);
    return true;
  }

  Future<void> _connectAndSendFromPayload(Map<String, dynamic> data) async {
    final s = AppStrings.of(context);
    setState(() {
      _isProcessing = true;
      _statusMessage = s.connectingToReceiver;
    });

    final res = widget.returnPayloadOnly
        ? await widget.controller.connectToHotspot(
            data,
            strings: s,
            onStatus: (msg) {
              if (mounted) {
                setState(() => _statusMessage = msg);
              }
            },
          )
        : await widget.controller.connectToHotspotAndSend(
            data,
            strings: s,
            onStatus: (msg) {
              if (mounted) {
                setState(() => _statusMessage = msg);
              }
            },
          );

    if (!mounted) return;

    if (!res.success || res.peer == null) {
      setState(() {
        _isProcessing = false;
        _statusMessage = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.errorMessage ?? s.couldNotConnectPeer),
          backgroundColor: AppTheme.errorColor,
        ),
      );
      return;
    }

    if (res.usedSameWifi5Ghz || res.usedLanFallback) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.usedSameWifi5Ghz
                ? s.connectedSame5GhzWifi
                : s.connectedFallbackWifi,
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    if (widget.returnPayloadOnly) {
      Navigator.pop(context, res);
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => TransferScreen(controller: widget.controller),
      ),
    );
  }

  Future<void> _sendToDirectPeer(DeviceInfo peer) async {
    if (widget.returnPayloadOnly) {
      Navigator.pop(context, HotspotConnectResult(success: true, peer: peer));
      return;
    }
    await Smart5GhzUpgradeDialog.proceedOrUpgrade(
      context: context,
      controller: widget.controller,
      peer: peer,
      onNavigateToTransfer: () {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => TransferScreen(controller: widget.controller),
          ),
        );
      },
    );
  }

  Future<void> _pickAndDecodeQrImage() async {
    final s = AppStrings.of(context);
    try {
      final picked = await FilePicker.pickFiles(type: FileType.image);
      if (picked.isEmpty) return;
      final path = picked.first.path;
      if (path == null) return;

      setState(() {
        _isProcessing = true;
        _statusMessage = s.decodingQrImage;
      });

      final data = await QrScannerScreen.decodeQrPayloadFromFile(path);
      if (data == null) {
        if (!mounted) return;
        setState(() {
          _isProcessing = false;
          _statusMessage = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.invalidOmdaQr),
            backgroundColor: AppTheme.errorColor,
          ),
        );
        return;
      }

      await _connectAndSendFromPayload(data);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _statusMessage = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.noQrFoundInImage),
          backgroundColor: AppTheme.errorColor,
        ),
      );
    }
  }

  Future<void> _connectManualIp() async {
    final s = AppStrings.of(context);
    final ip = _ipController.text.trim();
    if (ip.isEmpty) return;

    setState(() {
      _isProcessing = true;
      _statusMessage = s.connectingToIp(ip);
    });

    final res = await HotspotConnector.connectByManualIp(
      ip: ip,
      strings: s,
    );

    if (!mounted) return;
    if (!res.success || res.peer == null) {
      setState(() {
        _isProcessing = false;
        _statusMessage = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.errorMessage ?? 'Connection failed'),
          backgroundColor: AppTheme.errorColor,
        ),
      );
      return;
    }

    if (widget.returnPayloadOnly) {
      Navigator.pop(context, res);
      return;
    }
    await _sendToDirectPeer(res.peer!);
  }

  Future<void> _connectManualHotspot() async {
    final ssid = _ssidController.text.trim();
    final pass = _passController.text;
    if (ssid.isEmpty) return;

    await _connectAndSendFromPayload({
      'type': 'omda_p2p_group',
      'ssid': ssid,
      'password': pass,
      'ip': '192.168.49.1',
      'port': 53318,
      'name': ssid,
      'os': 'android',
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final filesCount = widget.controller.selectedFiles.length;

    if (!_hasCameraScanner) {
      return _buildDesktopConnectView(context, strings, filesCount);
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Camera Feed ───────────────────────────────────
          MobileScanner(
            controller: _scannerController!,
            onDetect: _handleBarcodeDetected,
          ),

          // ── Viewfinder Overlay ────────────────────────────
          AnimatedBuilder(
            animation: _animController!,
            builder: (context, _) {
              return CustomPaint(
                painter: _ScannerOverlayPainter(
                  progress: _animController!.value,
                  isProcessing: _isProcessing,
                ),
              );
            },
          ),

          // ── Top Bar ───────────────────────────────────────
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        icon: const AppBackIcon(
                          color: Colors.white,
                          size: 20,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        strings.filesSelectedLabel(filesCount),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        icon: Icon(
                          _torchActive ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                          color: _torchActive ? Colors.yellow : Colors.white,
                          size: 20,
                        ),
                        onPressed: () async {
                          await _scannerController?.toggleTorch();
                          setState(() {
                            _torchActive = !_torchActive;
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── Bottom Instructions ───────────────────────────
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppTheme.primaryColor.withValues(alpha: 0.25),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.qr_code_scanner_rounded,
                          color: AppTheme.primaryLight,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          strings.pointCameraAtQr,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── Connecting Modal Overlay ──────────────────────
          if (_isProcessing)
            Container(
              color: Colors.black.withValues(alpha: 0.75),
              child: Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 32),
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: AppTheme.darkCard,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: AppTheme.primaryColor.withValues(alpha: 0.4),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primaryColor.withValues(alpha: 0.2),
                        blurRadius: 30,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 48,
                        height: 48,
                        child: CircularProgressIndicator(
                          strokeWidth: 3.5,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppTheme.primaryColor,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        _statusMessage,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        strings.acceptSystemPromptHint,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.darkMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDesktopConnectView(
      BuildContext context, AppStrings strings, int filesCount) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final totalBytes = widget.controller.selectedFiles.fold<int>(
      0,
      (sum, f) => sum + f.size,
    );

    return Scaffold(
      backgroundColor: isDark ? AppTheme.darkBackground : AppTheme.bgLight,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const AppBackIcon(size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          strings.selectReceiver,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
        ),
        actions: [
          if (filesCount > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '${strings.filesCountLabel(filesCount)} (${FormatUtils.formatBytes(totalBytes)})',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                children: [
                  // ── 1. Nearby Devices (Same Wi-Fi) ────────────────
                  Text(
                    strings.nearbySameWifi,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ListenableBuilder(
                    listenable: widget.controller,
                    builder: (context, _) {
                      final peers = widget.controller.discoveredPeers;
                      if (peers.isEmpty) {
                        return Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: isDark ? AppTheme.darkCard : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.black.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  strings.searchingMobileHint,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return Column(
                        children: peers.map((peer) {
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: isDark ? AppTheme.darkCard : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: AppTheme.primaryColor.withValues(alpha: 0.25),
                              ),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              leading: CircleAvatar(
                                backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.14),
                                child: Icon(
                                  peer.deviceType == DeviceType.desktop
                                      ? Icons.laptop_windows_rounded
                                      : Icons.phone_android_rounded,
                                  color: AppTheme.primaryColor,
                                ),
                              ),
                              title: Text(
                                peer.name,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: UnitText(
                                '${peer.os.toUpperCase()} · ${peer.ipAddresses.isNotEmpty ? peer.ipAddresses.first : ""}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                                ),
                              ),
                              trailing: ElevatedButton(
                                onPressed: () => _sendToDirectPeer(peer),
                                child: Text(strings.send),
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                  const SizedBox(height: 24),

                  // ── 2. QR Image Upload & Hotspot/IP Options ───────
                  Text(
                    strings.orConnectQrMobile,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Upload QR Image Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? AppTheme.darkCard : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.06),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppTheme.primaryColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.qr_code_2_rounded,
                            color: AppTheme.primaryColor,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings.uploadQrImage,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              Text(
                                strings.uploadQrImageSub,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: _pickAndDecodeQrImage,
                          icon: const Icon(Icons.upload_file_rounded, size: 18),
                          label: Text(strings.chooseImage),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Mode Selector (Mobile Wi-Fi | Manual IP | Paste QR)
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: isDark ? AppTheme.darkCard : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.06),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<int>(
                          segments: [
                            ButtonSegment(
                              value: 0,
                              label: Text(strings.mobileWifi),
                              icon: const Icon(Icons.wifi_tethering_rounded, size: 17),
                            ),
                            ButtonSegment(
                              value: 1,
                              label: Text(strings.manualIp),
                              icon: const Icon(Icons.lan_rounded, size: 17),
                            ),
                            ButtonSegment(
                              value: 2,
                              label: Text(strings.pasteQr),
                              icon: const Icon(Icons.code_rounded, size: 17),
                            ),
                          ],
                          selected: {_desktopModeIndex},
                          onSelectionChanged: (sel) {
                            setState(() => _desktopModeIndex = sel.first);
                          },
                        ),
                        const SizedBox(height: 16),

                        if (_desktopModeIndex == 0) ...[
                          TextField(
                            controller: _ssidController,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText: strings.networkSsidUnderQr,
                              hintText: 'DIRECT-xx-OmdaXXXX',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _passController,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText: strings.passwordLabel,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          ElevatedButton.icon(
                            onPressed: _connectManualHotspot,
                            icon: const Icon(Icons.wifi_rounded),
                            label: Text(strings.connectAndSend),
                          ),
                        ] else if (_desktopModeIndex == 1) ...[
                          TextField(
                            controller: _ipController,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText: strings.mobileIpAddress,
                              hintText: '192.168.1.15',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          ElevatedButton.icon(
                            onPressed: _connectManualIp,
                            icon: const Icon(Icons.send_rounded),
                            label: Text(strings.connectAndSend),
                          ),
                        ] else ...[
                          TextField(
                            controller: _jsonController,
                            textDirection: TextDirection.ltr,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: strings.pasteQrJson,
                              hintText: '{"type":"omda_p2p_group",...}',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          ElevatedButton.icon(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              final ok = await _tryProcessRawQrPayload(_jsonController.text);
                              if (!ok && mounted) {
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(strings.invalidQrJson),
                                    backgroundColor: AppTheme.errorColor,
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.qr_code_rounded),
                            label: Text(strings.connectAndSend),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (_isProcessing)
            Container(
              color: Colors.black.withValues(alpha: 0.7),
              child: Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 32),
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.darkCard : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 18),
                      Text(
                        _statusMessage,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Draws the darkened scanner frame, 4 corner brackets, and animated laser line
class _ScannerOverlayPainter extends CustomPainter {
  final double progress;
  final bool isProcessing;

  _ScannerOverlayPainter({
    required this.progress,
    required this.isProcessing,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const boxSize = 260.0;
    final left = (size.width - boxSize) / 2;
    final top = (size.height - boxSize) / 2 - 20;
    final rect = Rect.fromLTWH(left, top, boxSize, boxSize);

    // Darkened surrounding background
    final bgPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(20)))
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      bgPath,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    // 4 Corner brackets
    final cornerPaint = Paint()
      ..color = isProcessing ? AppTheme.successColor : AppTheme.primaryLight
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;

    const cornerLen = 28.0;
    const r = 16.0;

    // Top-Left
    final tl = Path()
      ..moveTo(left, top + cornerLen)
      ..lineTo(left, top + r)
      ..arcToPoint(Offset(left + r, top), radius: const Radius.circular(r))
      ..lineTo(left + cornerLen, top);
    canvas.drawPath(tl, cornerPaint);

    // Top-Right
    final tr = Path()
      ..moveTo(left + boxSize - cornerLen, top)
      ..lineTo(left + boxSize - r, top)
      ..arcToPoint(
        Offset(left + boxSize, top + r),
        radius: const Radius.circular(r),
      )
      ..lineTo(left + boxSize, top + cornerLen);
    canvas.drawPath(tr, cornerPaint);

    // Bottom-Left
    final bl = Path()
      ..moveTo(left, top + boxSize - cornerLen)
      ..lineTo(left, top + boxSize - r)
      ..arcToPoint(
        Offset(left + r, top + boxSize),
        radius: const Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(left + cornerLen, top + boxSize);
    canvas.drawPath(bl, cornerPaint);

    // Bottom-Right
    final br = Path()
      ..moveTo(left + boxSize - cornerLen, top + boxSize)
      ..lineTo(left + boxSize - r, top + boxSize)
      ..arcToPoint(
        Offset(left + boxSize, top + boxSize - r),
        radius: const Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(left + boxSize, top + boxSize - cornerLen);
    canvas.drawPath(br, cornerPaint);

    // Animated laser scan line with soft glowing trail
    if (!isProcessing) {
      final lineY = top + 12 + (progress * (boxSize - 24));

      // 1. Soft vertical glow gradient
      final glowPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppTheme.primaryLight.withValues(alpha: 0.28),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(left + 6, lineY, boxSize - 12, 22))
        ..style = PaintingStyle.fill;

      canvas.drawRect(
        Rect.fromLTWH(left + 6, lineY, boxSize - 12, 22),
        glowPaint,
      );

      // 2. Crisp laser line
      final laserPaint = Paint()
        ..shader = const LinearGradient(
          colors: [
            Colors.transparent,
            AppTheme.primaryLight,
            Colors.white,
            AppTheme.primaryLight,
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(left, lineY - 1, boxSize, 3))
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(
        Offset(left + 8, lineY),
        Offset(left + boxSize - 8, lineY),
        laserPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScannerOverlayPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.isProcessing != isProcessing;
}
