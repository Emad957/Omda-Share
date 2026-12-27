import 'dart:io';
import '../../core/logger.dart';

class NetworkInterfaceHelper {
  static bool _isCgnatAddress(InternetAddress addr) {
    if (addr.type != InternetAddressType.IPv4) return false;
    final b = addr.rawAddress;
    return b[0] == 100 && b[1] >= 64 && b[1] <= 127;
  }

  /// Retrieves all valid IPv4 addresses for the current device
  static Future<List<String>> getLocalIPv4Addresses() async {
    final ips = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );

      for (final interface in interfaces) {
        // Skip common virtual, tunnel, VPN, or proxy interfaces
        final name = interface.name.toLowerCase();
        if (name.contains('virtual') ||
            name.contains('vethernet') ||
            name.contains('wsl') ||
            name.contains('vmware') ||
            name.contains('docker') ||
            name.contains('tun') ||
            name.contains('tap') ||
            name.contains('wintun') ||
            name.contains('vpn') ||
            name.contains('karing') ||
            name.contains('clash') ||
            name.contains('v2ray') ||
            name.contains('xray') ||
            name.contains('sing') ||
            name.contains('nekobox') ||
            name.contains('wireguard') ||
            name.contains('tailscale') ||
            name.contains('zerotier') ||
            name.contains('openvpn') ||
            name.contains('anyconnect') ||
            name.contains('forti') ||
            name.contains('pulse') ||
            name.contains('psiphon')) {
          continue;
        }

        for (final addr in interface.addresses) {
          final a = addr.address;
          // Filter loopback, link-local, proxy fake-IP (198.18.0.0/15), and CGNAT (100.64.0.0/10)
          if (!addr.isLoopback &&
              !addr.isLinkLocal &&
              !a.startsWith('169.254.') &&
              !a.startsWith('198.18.') &&
              !a.startsWith('198.19.') &&
              !_isCgnatAddress(addr)) {
            ips.add(a);
          }
        }
      }

      // Prioritize router LAN addresses over virtual hotspot/ICS subnets
      // (.137.* / .173.*) so peers try fast LAN IPs first.
      ips.sort((a, b) {
        int rank(String ip) {
          if (ip.startsWith('192.168.173.') || ip.startsWith('192.168.137.')) {
            return 4;
          }
          if (ip.startsWith('192.168.')) return 1;
          if (ip.startsWith('172.')) return 2;
          if (ip.startsWith('10.')) return 3;
          return 5;
        }
        return rank(a).compareTo(rank(b));
      });

      // If no filtered IPs found, fall back to any non-loopback
      if (ips.isEmpty) {
        for (final interface in interfaces) {
          for (final addr in interface.addresses) {
            if (!addr.isLoopback) {
              ips.add(addr.address);
            }
          }
        }
      }
    } catch (e, st) {
      AppLogger.error('Failed to enumerate network interfaces', e, st);
    }

    if (ips.isEmpty) {
      ips.add('127.0.0.1');
    }

    return ips;
  }

  /// Orders [targetIps] so addresses sharing a `/24` subnet with any local IP
  /// come first, and virtual ICS/hotspot pools (.173.*/.137.*) come last.
  static List<String> prioritizeTargetIps(
    List<String> targetIps,
    List<String> localIps,
  ) {
    if (targetIps.length <= 1) return List<String>.from(targetIps);

    final localSubnets = <String>{};
    for (final ip in localIps) {
      final parts = ip.split('.');
      if (parts.length == 4) {
        localSubnets.add('${parts[0]}.${parts[1]}.${parts[2]}.');
      }
    }

    int score(String ip) {
      final parts = ip.split('.');
      final subnet = parts.length == 4 ? '${parts[0]}.${parts[1]}.${parts[2]}.' : '';
      if (subnet.isNotEmpty && localSubnets.contains(subnet)) return 0;
      if (ip.startsWith('192.168.173.') || ip.startsWith('192.168.137.')) {
        return 3;
      }
      if (ip.startsWith('192.168.') || ip.startsWith('172.') || ip.startsWith('10.')) {
        return 1;
      }
      return 2;
    }

    final indexed = targetIps.asMap().entries.toList();
    indexed.sort((a, b) {
      final cmp = score(a.value).compareTo(score(b.value));
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  /// Calculates the subnet broadcast address for a given IP (defaulting to x.x.x.255)
  static String getSubnetBroadcast(String ip) {
    final parts = ip.split('.');
    if (parts.length == 4) {
      return '${parts[0]}.${parts[1]}.${parts[2]}.255';
    }
    return '255.255.255.255';
  }

  // Resolving the gateway on Windows spawns PowerShell, and discovery asks for
  // it on every beacon (every 1.5 s). Cache it so the desktop stops paying for
  // a process spawn ten times a second.
  static String? _cachedGateway;
  static DateTime? _cachedGatewayAt;
  static const Duration _gatewayTtl = Duration(seconds: 60);

  /// Attempts to determine the default gateway IPv4 (Phone hotspot host IP)
  static Future<String?> getDefaultGatewayIPv4() async {
    final cachedAt = _cachedGatewayAt;
    if (cachedAt != null &&
        DateTime.now().difference(cachedAt) < _gatewayTtl) {
      return _cachedGateway;
    }

    String? resolved;
    try {
      if (Platform.isWindows) {
        final result = await Process.run(
          'powershell',
          ['-NoProfile', '-NonInteractive', '-Command', '(Get-NetRoute -DestinationPrefix "0.0.0.0/0" | Select-Object -First 1).NextHop'],
        ).timeout(const Duration(seconds: 5));
        final output = result.stdout.toString().trim();
        if (output.isNotEmpty && output != '0.0.0.0' && output.split('.').length == 4) {
          resolved = output;
        }
      } else if (Platform.isAndroid || Platform.isLinux || Platform.isMacOS) {
        // Common Android tethering default gateways
        final localIps = await getLocalIPv4Addresses();
        for (final ip in localIps) {
          if (ip.startsWith('192.168.43.')) {
            resolved = '192.168.43.1';
            break;
          }
          if (ip.startsWith('192.168.49.')) {
            resolved = '192.168.49.1';
            break;
          }
        }
      }
    } catch (e) {
      AppLogger.warning('Could not resolve default gateway: $e');
    }

    _cachedGateway = resolved;
    _cachedGatewayAt = DateTime.now();
    return resolved;
  }

  /// Queries physical link properties (Wi-Fi band, radio type, link speed in Mbps)
  static Future<Map<String, dynamic>> getPhysicalLinkInfo() async {
    final result = <String, dynamic>{
      'interfaceType': 'Unknown',
      'band': 'Unknown',
      'is5Ghz': false,
      'linkSpeedMbps': -1,
      'summary': 'Link: Unknown',
    };

    try {
      if (Platform.isWindows) {
        // First check for WLAN interface
        final wlanResult = await Process.run(
          'netsh',
          ['wlan', 'show', 'interfaces'],
        ).timeout(const Duration(seconds: 5));
        final wlanOut = wlanResult.stdout.toString();
        if (wlanOut.contains('Radio type') ||
            wlanOut.contains('Band') ||
            wlanOut.contains('Receive rate') ||
            RegExp(r'(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}').hasMatch(wlanOut)) {
          result['interfaceType'] = 'Wi-Fi';
          final bandMatch = RegExp(
            r'Band\s*:\s*(5|6)\s*GHz',
            caseSensitive: false,
          ).firstMatch(wlanOut);
          final channelMatch = RegExp(
            r'(?:Channel|قناة|Canal|Kanal)\s*:\s*(\d+)',
            caseSensitive: false,
          ).firstMatch(wlanOut);
          final channel =
              channelMatch != null ? int.tryParse(channelMatch.group(1)!) : null;
          final is5G = bandMatch != null ||
              (channel != null && channel >= 36) ||
              (channel == null &&
                  (wlanOut.contains('802.11ac') ||
                      RegExp(r'\b802\.11a\b').hasMatch(wlanOut)));
          result['band'] = is5G ? '5 GHz' : '2.4 GHz';
          result['is5Ghz'] = is5G;

          final rateMatch = RegExp(
            r'(?:Receive|Transmit) rate\s*\(Mbps\)\s*:\s*([0-9.]+)',
            caseSensitive: false,
          ).firstMatch(wlanOut);
          if (rateMatch != null) {
            result['linkSpeedMbps'] =
                double.tryParse(rateMatch.group(1) ?? '')?.round() ?? -1;
          }
          final signalMatch = RegExp(
            r'Signal\s*:\s*([0-9.]+)\s*%',
            caseSensitive: false,
          ).firstMatch(wlanOut);
          if (signalMatch != null) {
            result['signalPercent'] =
                double.tryParse(signalMatch.group(1) ?? '')?.round() ?? -1;
          }
          result['summary'] = 'Wi-Fi: ${result['band']} (${result['linkSpeedMbps']} Mbps)';
          return result;
        }

        // If no WLAN, query active Ethernet/physical adapter
        final psResult = await Process.run('powershell', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          "Get-NetAdapter | Where-Object { \$_.Status -eq 'Up' -and \$_.InterfaceDescription -notmatch 'Virtual|Tunnel|TAP|VPN|Karing|WSL' } | Select-Object -First 1 -ExpandProperty LinkSpeed"
        ]).timeout(const Duration(seconds: 5));
        final psOut = psResult.stdout.toString().trim();
        if (psOut.isNotEmpty) {
          result['interfaceType'] = 'Ethernet';
          result['band'] = 'Wired';
          result['is5Ghz'] = false;
          result['summary'] = 'Ethernet ($psOut)';
          final numMatch = RegExp(r'([0-9]+)\s*(?:Mbps|Gbps)', caseSensitive: false).firstMatch(psOut);
          if (numMatch != null) {
            int speed = int.tryParse(numMatch.group(1) ?? '') ?? -1;
            if (psOut.toLowerCase().contains('gbps')) speed *= 1000;
            result['linkSpeedMbps'] = speed;
          }
          return result;
        }
      }
    } catch (e) {
      AppLogger.warning('Could not query physical link info: $e');
    }

    return result;
  }
}
