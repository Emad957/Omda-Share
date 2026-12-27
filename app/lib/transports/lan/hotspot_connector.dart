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
  final bool alreadyConnected;

  const HotspotConnectResult({
    required this.success,
    this.peer,
    this.localIp,
    this.errorMessage,
    this.wifiInterferenceDetected = false,
    this.usedLanFallback = false,
    this.usedSameWifi5Ghz = false,
    this.unsupported5GhzLocal = false,
    this.alreadyConnected = false,
  });
}

/// Unified connector for QR payloads (`WIFI:...;;`, `omda_p2p_group`,
/// `omda_hotspot`, `omdashare_peer`) across Windows and Android.
class HotspotConnector {
  static String _escapeWifiField(String value) {
    return value
        .replaceAll('\\', '\\\\')
        .replaceAll(';', '\\;')
        .replaceAll(',', '\\,')
        .replaceAll(':', '\\:')
        .replaceAll('"', '\\"');
  }

  static String _unescapeWifiField(String value) {
    final out = StringBuffer();
    for (int i = 0; i < value.length; i++) {
      final ch = value[i];
      if (ch == '\\' && i + 1 < value.length) {
        out.write(value[i + 1]);
        i++;
      } else {
        out.write(ch);
      }
    }
    return out.toString();
  }

  /// Encodes credentials in the standard Wi-Fi Alliance QR format
  /// (`WIFI:T:WPA;S:<ssid>;P:<password>;;`) readable by Android Wi-Fi Settings,
  /// system camera apps, and OmdaShare's own scanner.
  static String encodeWifiQrPayload({
    required String ssid,
    required String password,
    bool hidden = false,
  }) {
    final auth = password.isEmpty ? 'nopass' : 'WPA';
    final buf = StringBuffer('WIFI:T:$auth;S:${_escapeWifiField(ssid)};');
    if (password.isNotEmpty) {
      buf.write('P:${_escapeWifiField(password)};');
    }
    if (hidden) {
      buf.write('H:true;');
    }
    buf.write(';');
    return buf.toString();
  }

  /// Parses a standard Wi-Fi QR string (`WIFI:T:WPA;S:...;P:...;;`) into an
  /// OmdaShare connection map. Returns `null` if [raw] is not a valid Wi-Fi QR.
  static Map<String, dynamic>? parseWifiQrPayload(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.toUpperCase().startsWith('WIFI:')) return null;

    final body = trimmed.substring(5);
    final fields = <String, String>{};
    final token = StringBuffer();
    bool escaped = false;

    void flushToken() {
      final part = token.toString();
      token.clear();
      if (part.isEmpty) return;
      final colon = part.indexOf(':');
      if (colon <= 0) return;
      final key = part.substring(0, colon).toUpperCase();
      final val = _unescapeWifiField(part.substring(colon + 1));
      fields[key] = val;
    }

    for (int i = 0; i < body.length; i++) {
      final ch = body[i];
      if (escaped) {
        token.write('\\');
        token.write(ch);
        escaped = false;
      } else if (ch == '\\') {
        escaped = true;
      } else if (ch == ';') {
        flushToken();
      } else {
        token.write(ch);
      }
    }
    flushToken();

    final ssid = fields['S'] ?? '';
    if (ssid.isEmpty) return null;
    final password = fields['P'] ?? '';
    final isDirect = ssid.startsWith('DIRECT-');
    final ip = isDirect ? '192.168.49.1' : '192.168.43.1';

    return {
      'type': isDirect ? 'omda_p2p_group' : 'omda_hotspot',
      'ssid': ssid,
      'password': password,
      'ip': ip,
      'port': 53318,
      'id': 'qr_peer_$ip',
      'name': ssid,
      'os': 'android',
      'fromWifiQr': true,
    };
  }

  /// Finds a local IPv4 address matching the same `/24` prefix as [targetIp]
  /// (e.g., `192.168.49.*` for `192.168.49.1`).
  static Future<String?> findLocalSubnetIp(String targetIp) async {
    final parts = targetIp.split('.');
    if (parts.length != 4) return null;
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}.';
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.address.startsWith(prefix)) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Returns a successful result immediately if this device is already
  /// connected to the target P2P/hotspot AP and [targetIp]:[port] is reachable.
  static Future<HotspotConnectResult?> checkAlreadyConnected(
    Map<String, dynamic> data, {
    Duration timeout = const Duration(milliseconds: 900),
  }) async {
    final type = data['type']?.toString() ?? '';
    if (type != 'omda_p2p_group' && type != 'omda_hotspot') return null;

    final ssid = data['ssid']?.toString() ?? '';
    final defaultIp = type == 'omda_p2p_group' ? '192.168.49.1' : '192.168.43.1';
    final ip = (data['ip']?.toString() ?? '').isNotEmpty
        ? data['ip'].toString()
        : defaultIp;
    final port = (data['port'] as num?)?.toInt() ?? 53318;
    final name = data['name']?.toString() ?? 'Mobile Device';
    final id = data['id']?.toString() ?? 'qr_peer_$ip';
    final os = data['os']?.toString() ?? 'android';

    final isDirectOrHotspotSubnet =
        ip.startsWith('192.168.49.') || ip.startsWith('192.168.43.');
    if (!isDirectOrHotspotSubnet) return null;

    final isP2pGroupSubnet = ip.startsWith('192.168.49.');
    final localSubnetIp = await findLocalSubnetIp(ip);
    if (!isP2pGroupSubnet || localSubnetIp == null) return null;

    final reachable = await _findReachableLanIp([ip], port, timeout: timeout);
    if (reachable == null) return null;

    AppLogger.info(
      'Already connected to target network $ssid ($ip:$port, localIp=$localSubnetIp) — skipping reconnect',
    );
    return HotspotConnectResult(
      success: true,
      peer: DeviceInfo(
        id: id,
        name: name,
        deviceType: _parseDeviceType(os),
        ipAddresses: [ip],
        port: port,
        os: os,
      ),
      localIp: localSubnetIp,
      alreadyConnected: true,
    );
  }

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
    bool allowSpecifierFallback = true,
    bool autoFallbackToLan = true,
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
