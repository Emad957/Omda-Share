import 'dart:io';
import 'package:flutter/widgets.dart';
import '../../core/app_strings.dart';
import '../../core/logger.dart';
import '../../domain/models/device_info.dart';
import '../../services/windows_hotspot_service.dart';

class HotspotConnectResult {
  final bool success;
  final DeviceInfo? peer;
  final String? localIp;
  final String? errorMessage;
  final bool wifiInterferenceDetected;
  final bool usedLanFallback;
  final bool usedSameWifi5Ghz;
  final bool unsupported5GhzLocal;

  const HotspotConnectResult({
    required this.success,
    this.peer,
    this.localIp,
    this.errorMessage,
    this.wifiInterferenceDetected = false,
    this.usedLanFallback = false,
    this.usedSameWifi5Ghz = false,
    this.unsupported5GhzLocal = false,
  });
}

/// Unified connector for QR payloads (`omda_p2p_group`, `omda_hotspot`,
/// `omdashare_peer`) across Windows and Android.
class HotspotConnector {
  /// Strips loopback and ephemeral P2P/hotspot addresses so `lanIps` strictly
  /// contains routable LAN addresses.
  static List<String> filterLanIps(List<String> ips) {
    return ips
        .map((e) => e.trim())
        .where(
          (ip) =>
              ip.isNotEmpty &&
              !ip.startsWith('127.') &&
              !ip.startsWith('0.') &&
              !ip.startsWith('192.168.49.') &&
              !ip.startsWith('192.168.43.') &&
              !ip.startsWith('192.168.137.'),
        )
        .toSet()
        .toList();
  }

  static Future<String?> _findReachableLanIp(
    List<String> ips,
    int port, {
    Duration timeout = const Duration(milliseconds: 1200),
  }) async {
    for (final ip in ips) {
      Socket? socket;
      try {
        socket = await Socket.connect(ip, port, timeout: timeout);
        socket.destroy();
        return ip;
      } catch (_) {
        socket?.destroy();
      }
    }
    return null;
  }

  static DeviceType _parseDeviceType(String? os) {
    final lower = (os ?? '').toLowerCase();
    if (lower.contains('windows') ||
        lower.contains('mac') ||
        lower.contains('linux')) {
      return DeviceType.desktop;
    }
    return DeviceType.phone;
  }

  /// Connects to the peer described in [data] (from a QR code or pasted JSON).
  static Future<HotspotConnectResult> connectFromQrPayload(
    Map<String, dynamic> data, {
    AppStrings? strings,
    bool isArabic = false,
    void Function(String status)? onStatus,
  }) async {
    final s = strings ?? AppStrings(isArabic ? const Locale('ar') : const Locale('en'));
    final type = data['type']?.toString() ?? '';

    if (type == 'omda_p2p_group' || type == 'omda_hotspot') {
      final ssid = data['ssid']?.toString() ?? '';
      final password = data['password']?.toString() ?? '';
      final defaultIp = type == 'omda_p2p_group' ? '192.168.49.1' : '192.168.43.1';
      final ip = (data['ip']?.toString() ?? '').isNotEmpty
          ? data['ip'].toString()
          : defaultIp;
      final port = (data['port'] as num?)?.toInt() ?? 53318;
      final name = data['name']?.toString() ?? 'Mobile Device';
      final id = data['id']?.toString() ?? 'qr_peer_$ip';
      final os = data['os']?.toString() ?? 'android';
      final qrRouterFreq = (data['routerFreq'] as num?)?.toInt() ?? 0;
      final qrRouterBand = (data['routerBand']?.toString() ?? '').toLowerCase();
      final peerOn5GhzWifi = qrRouterFreq >= 4900 ||
          qrRouterBand == '5ghz' ||
          qrRouterBand == '6ghz';
      final lanIps = filterLanIps(
        (data['lanIps'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
      );

      DeviceInfo makeLanPeer(String targetIp) => DeviceInfo(
            id: id,
            name: name,
            deviceType: _parseDeviceType(os),
            ipAddresses: [targetIp, ...lanIps.where((x) => x != targetIp)],
            port: port,
            os: os,
            wifiBand: peerOn5GhzWifi ? '5GHz' : '',
          );

      if (ssid.isEmpty) {
        return HotspotConnectResult(
          success: false,
          errorMessage: s.missingSsidQr,
        );
      }

      String? localIp;
      if (Platform.isWindows) {
        onStatus?.call(s.connectingMobileNet(ssid));
        final res = await WindowsHotspotService.connectToNetwork(
          ssid: ssid,
          password: password,
          targetIp: ip,
          targetPort: port,
          onProgress: (msg) => AppLogger.info(msg),
        );
        if (!res.success) {
          final fallbackIp = lanIps.isNotEmpty
              ? await _findReachableLanIp(lanIps, port)
              : null;
          if (fallbackIp != null) {
            AppLogger.info(
              'Windows hotspot join failed; falling back to Wi-Fi LAN $fallbackIp:$port',
            );
            return HotspotConnectResult(
              success: true,
              peer: makeLanPeer(fallbackIp),
              usedLanFallback: true,
            );
          }
          return HotspotConnectResult(
            success: false,
            errorMessage: res.errorMessage ?? s.couldNotConnectSsid(ssid),
          );
        }
        localIp = res.localIp;
      }

      final peer = DeviceInfo(
        id: id,
        name: name,
        deviceType: _parseDeviceType(os),
        ipAddresses: [ip],
        port: port,
        os: os,
      );

      return HotspotConnectResult(success: true, peer: peer, localIp: localIp);
    }

    if (type == 'omdashare_peer') {
      final ips = (data['ips'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList() ??
          [];
      final singleIp = data['ip']?.toString();
      if (singleIp != null && singleIp.isNotEmpty && !ips.contains(singleIp)) {
        ips.insert(0, singleIp);
      }

      if (ips.isEmpty) {
        return HotspotConnectResult(
          success: false,
          errorMessage: s.noIpInQr,
        );
      }

      final port = (data['port'] as num?)?.toInt() ?? 53318;
      final name = data['name']?.toString() ?? 'Peer Device';
      final id = data['id']?.toString() ?? 'qr_peer_${ips.first}';
      final os = data['os']?.toString() ?? 'android';

      onStatus?.call(s.connectingLanTo(name));

      final peer = DeviceInfo(
        id: id,
        name: name,
        deviceType: _parseDeviceType(os),
        ipAddresses: ips,
        port: port,
        os: os,
      );

      return HotspotConnectResult(success: true, peer: peer);
    }

    return HotspotConnectResult(
      success: false,
      errorMessage: s.unrecognizedQr,
    );
  }

  /// Connects directly to a peer by IP address and optional port.
  static Future<HotspotConnectResult> connectByManualIp({
    required String ip,
    int port = 53318,
    AppStrings? strings,
    bool isArabic = false,
  }) async {
    final s = strings ?? AppStrings(isArabic ? const Locale('ar') : const Locale('en'));
    final trimmed = ip.trim();
    if (trimmed.isEmpty) {
      return HotspotConnectResult(
        success: false,
        errorMessage: s.enterValidIp,
      );
    }

    try {
      final socket = await Socket.connect(
        trimmed,
        port,
        timeout: const Duration(seconds: 3),
      );
      await socket.close();

      return HotspotConnectResult(
        success: true,
        peer: DeviceInfo(
          id: 'manual_$trimmed',
          name: trimmed,
          deviceType: DeviceType.phone,
          ipAddresses: [trimmed],
          port: port,
          os: 'android',
        ),
      );
    } catch (e) {
      return HotspotConnectResult(
        success: false,
        errorMessage: s.couldNotReachManualIp(trimmed, port),
      );
    }
  }
}
