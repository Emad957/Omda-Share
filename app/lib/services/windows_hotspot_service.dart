import 'dart:convert';
import 'dart:io';
import 'dart:math';
import '../core/logger.dart';
import '../transports/lan/network_interface_helper.dart';

class WindowsHotspotResult {
  final bool success;
  final String? localIp;
  final String? errorMessage;

  const WindowsHotspotResult({
    required this.success,
    this.localIp,
    this.errorMessage,
  });
}

class WindowsWifiStatus {
  final bool hasAdapter;
  final bool isConnected;
  final String? currentSsid;
  final int? channel;
  final bool is5Ghz;
  final bool supports5Ghz;

  const WindowsWifiStatus({
    required this.hasAdapter,
    required this.isConnected,
    this.currentSsid,
    this.channel,
    this.is5Ghz = false,
    this.supports5Ghz = false,
  });
}

/// Connects a Windows PC to an Android Wi-Fi Direct group or Mobile Hotspot
/// using `netsh wlan` temporary profiles (no administrator privileges required
/// for `user=current` profiles).
class WindowsHotspotService {
  static String? _savedHomeSsid;
  static String? _activeTempSsid;
  static int _tempFileNonce = 0;

  static String? get savedHomeSsid => _savedHomeSsid;
  static bool get hasActiveHotspotSwitch => _activeTempSsid != null;

  /// Reads the current Windows Wi-Fi connection band, SSID, and 5GHz capability.
  static Future<WindowsWifiStatus> getWifiStatus() async {
    if (!Platform.isWindows) {
      return const WindowsWifiStatus(hasAdapter: false, isConnected: false);
    }

    bool hasAdapter = false;
    bool isConnected = false;
    String? currentSsid;
    int? channel;
    bool is5Ghz = false;
    bool supports5Ghz = false;

    // 1. Locale-independent query via PowerShell Get-NetAdapter / Get-NetConnectionProfile.
    try {
      const psScript = r'''
$wlan = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.PhysicalMediaType -match '802\.11' -or $_.MediaType -match '802\.11' })
$hasAdapter = $wlan.Count -gt 0
$connected = $false
$profileName = $null
if ($hasAdapter) {
  $upAliases = @($wlan | Where-Object { $_.Status -eq 'Up' } | Select-Object -ExpandProperty Name)
  if ($upAliases.Count -gt 0) {
    $connected = $true
    $prof = Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object { $upAliases -contains $_.InterfaceAlias } | Select-Object -First 1
    if ($null -ne $prof -and $null -ne $prof.Name) {
      $profileName = [string]$prof.Name
    }
  }
}
[PSCustomObject]@{
  hasAdapter = $hasAdapter
  isConnected = $connected
  profileName = $profileName
} | ConvertTo-Json -Compress
''';
      final psRes = await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', psScript],
      ).timeout(const Duration(seconds: 6));
      if (psRes.exitCode == 0) {
        final raw = psRes.stdout.toString().trim();
        if (raw.startsWith('{')) {
          final map = jsonDecode(raw) as Map<String, dynamic>;
          hasAdapter = map['hasAdapter'] == true;
          isConnected = map['isConnected'] == true;
          final prof = map['profileName'] as String?;
          if (prof != null && prof.trim().isNotEmpty) {
            currentSsid = prof.trim();
          }
        }
      }
    } catch (e) {
      AppLogger.warning('Failed to query Windows Wi-Fi via PowerShell: $e');
    }

    // 2. Supplement with netsh numeric/protocol fields (exact SSID, channel, band, radio type).
    try {
      final ifaceRes = await Process.run(
        'netsh',
        ['wlan', 'show', 'interfaces'],
      ).timeout(const Duration(seconds: 5));
      final out = ifaceRes.stdout.toString();
      if (ifaceRes.exitCode == 0 && !out.toLowerCase().contains('no wireless interface')) {
        if (RegExp(r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
            .hasMatch(out)) {
          hasAdapter = true;
        }
        final hasBssid = RegExp(r'(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}')
            .hasMatch(out);
        if (hasBssid) {
          isConnected = true;
        }
        final has5GhzBandToken = RegExp(r'(?:^|\s)(?:5|6)\s*GHz', multiLine: true)
            .hasMatch(out);
        if (has5GhzBandToken) {
          is5Ghz = true;
        }

        for (final rawLine in out.split('\n')) {
          final line = rawLine.trim();
          final colonIdx = line.indexOf(':');
          if (colonIdx <= 0) continue;
          final key = line.substring(0, colonIdx).trim().toLowerCase();
          final val = line.substring(colonIdx + 1).trim();

          if (key == 'ssid' && val.isNotEmpty) {
            currentSsid = val;
            isConnected = true;
          } else if (key == 'state' &&
              val.toLowerCase().contains('connected') &&
              !val.toLowerCase().contains('disconnected')) {
            isConnected = true;
          } else if (key == 'channel' ||
              key == 'قناة' ||
              key == 'canal' ||
              key == 'kanal') {
            final parsed = int.tryParse(val);
            if (parsed != null) {
              channel = parsed;
              if (parsed >= 36) is5Ghz = true;
            }
          } else if (key.contains('radio type') ||
              RegExp(r'802\.11(?:ac|ax|be|a\b)').hasMatch(val)) {
            // Note: 802.11ac/a are 5GHz; 802.11ax can be 2.4 or 5 so band/channel takes precedence.
            if (channel == null &&
                !has5GhzBandToken &&
                (val.contains('802.11ac') ||
                    RegExp(r'\b802\.11a\b').hasMatch(val))) {
              is5Ghz = true;
            }
          }
        }
      }
    } catch (e) {
      AppLogger.warning('Failed to read Windows Wi-Fi interface: $e');
    }

    try {
      final drvRes = await Process.run(
        'netsh',
        ['wlan', 'show', 'drivers'],
      ).timeout(const Duration(seconds: 5));
      final drvOut = drvRes.stdout.toString();
      if (drvRes.exitCode == 0) {
        supports5Ghz = drvOut.contains('802.11ac') ||
            drvOut.contains('802.11ax') ||
            drvOut.contains('802.11be') ||
            RegExp(r'\b802\.11a\b').hasMatch(drvOut);
      }
    } catch (_) {}

    return WindowsWifiStatus(
      hasAdapter: hasAdapter,
      isConnected: isConnected,
      currentSsid: currentSsid,
      channel: channel,
      is5Ghz: is5Ghz,
      supports5Ghz: supports5Ghz,
    );
  }
  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _buildWlanProfileXml(String ssid, String password) {
    final escapedSsid = _escapeXml(ssid);
    final hexSsid = utf8
        .encode(ssid)
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join();

    if (password.isEmpty) {
      return '''<?xml version="1.0"?>
<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">
  <name>$escapedSsid</name>
  <SSIDConfig>
    <SSID>
      <hex>$hexSsid</hex>
      <name>$escapedSsid</name>
    </SSID>
  </SSIDConfig>
  <connectionType>ESS</connectionType>
  <connectionMode>manual</connectionMode>
  <MSM>
    <security>
      <authEncryption>
        <authentication>open</authentication>
        <encryption>none</encryption>
        <useOneX>false</useOneX>
      </authEncryption>
    </security>
  </MSM>
</WLANProfile>''';
    }

    final escapedPass = _escapeXml(password);
    return '''<?xml version="1.0"?>
<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">
  <name>$escapedSsid</name>
  <SSIDConfig>
    <SSID>
      <hex>$hexSsid</hex>
      <name>$escapedSsid</name>
    </SSID>
  </SSIDConfig>
  <connectionType>ESS</connectionType>
  <connectionMode>manual</connectionMode>
  <MSM>
    <security>
      <authEncryption>
        <authentication>WPA2PSK</authentication>
        <encryption>AES</encryption>
        <useOneX>false</useOneX>
      </authEncryption>
      <sharedKey>
        <keyType>passPhrase</keyType>
        <protected>false</protected>
        <keyMaterial>$escapedPass</keyMaterial>
      </sharedKey>
    </security>
  </MSM>
</WLANProfile>''';
  }

  static String _nextTempFileSuffix() {
    _tempFileNonce++;
    final rand = Random.secure().nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return '${DateTime.now().microsecondsSinceEpoch}_${_tempFileNonce}_$rand';
  }

  /// Checks whether the Windows machine has an enabled Wi-Fi adapter.
  static Future<bool> hasWifiAdapter() async {
    if (!Platform.isWindows) return false;
    final status = await getWifiStatus();
    return status.hasAdapter;
  }

  /// Connects Windows to [ssid] with [password], then waits until the PC
  /// receives an IP and can reach [targetIp]:[targetPort] (if provided).
  static Future<WindowsHotspotResult> connectToNetwork({
    required String ssid,
    required String password,
    String? targetIp,
    int targetPort = 53318,
    Duration timeout = const Duration(seconds: 16),
    void Function(String message)? onProgress,
  }) async {
    if (!Platform.isWindows) {
      return const WindowsHotspotResult(
        success: false,
        errorMessage: 'WindowsHotspotService is only supported on Windows',
      );
    }

    if (ssid.trim().isEmpty) {
      return const WindowsHotspotResult(
        success: false,
        errorMessage: 'Network SSID is empty',
      );
    }

    final tempFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'omdashare_wlan_${_nextTempFileSuffix()}.xml',
    );
    bool profileAdded = false;
    bool connectAttempted = false;
    bool succeeded = false;

    try {
      // Remember current home/router SSID so we can automatically restore it after transfer.
      // Never overwrite _savedHomeSsid if we are already switched to a temporary hotspot
      // (even when that temporary hotspot does not start with 'DIRECT-').
      final status = await getWifiStatus();
      if (_activeTempSsid == null &&
          _savedHomeSsid == null &&
          status.isConnected &&
          status.currentSsid != null &&
          status.currentSsid != ssid &&
          !status.currentSsid!.startsWith('DIRECT-')) {
        _savedHomeSsid = status.currentSsid;
        AppLogger.info('Saved previous Windows Wi-Fi SSID: $_savedHomeSsid');
      }

      onProgress?.call('Adding Wi-Fi profile for $ssid...');
      await tempFile.writeAsString(_buildWlanProfileXml(ssid, password));

      final addRes = await Process.run('netsh', [
        'wlan',
        'add',
        'profile',
        'filename=${tempFile.path}',
        'user=current',
      ]).timeout(const Duration(seconds: 8));

      if (addRes.exitCode != 0) {
        final err = '${addRes.stdout} ${addRes.stderr}'.trim();
        AppLogger.error('netsh wlan add profile failed: $err');
        return WindowsHotspotResult(
          success: false,
          errorMessage: 'Could not add Wi-Fi profile ($err)',
        );
      }
      profileAdded = true;
      _activeTempSsid = ssid;

      onProgress?.call('Connecting to $ssid...');
      connectAttempted = true;
      final connRes = await Process.run('netsh', [
        'wlan',
        'connect',
        'name=$ssid',
        'ssid=$ssid',
      ]).timeout(const Duration(seconds: 8));

      if (connRes.exitCode != 0) {
        final err = '${connRes.stdout} ${connRes.stderr}'.trim();
        AppLogger.error('netsh wlan connect failed: $err');
        return WindowsHotspotResult(
          success: false,
          errorMessage: 'Could not connect to $ssid ($err)',
        );
      }

      // Poll until DHCP assigns an IP on the target subnet & TCP port is reachable.
      final deadline = DateTime.now().add(timeout);
      String? targetPrefix;
      if (targetIp != null && targetIp.contains('.')) {
        final parts = targetIp.split('.');
        if (parts.length == 4) {
          targetPrefix = '${parts[0]}.${parts[1]}.${parts[2]}.';
        }
      }

      String? matchedIp;
      while (DateTime.now().isBefore(deadline)) {
        final ips = await NetworkInterfaceHelper.getLocalIPv4Addresses();
        if (targetPrefix != null) {
          matchedIp = null;
          for (final ip in ips) {
            if (ip.startsWith(targetPrefix)) {
              matchedIp = ip;
              break;
            }
          }
        } else if (ips.isNotEmpty) {
          matchedIp = ips.first;
        }

        if (matchedIp != null) {
          if (targetIp == null || targetIp.isEmpty) {
            final currentStatus = await getWifiStatus();
            if (currentStatus.currentSsid == ssid) {
              succeeded = true;
              return WindowsHotspotResult(success: true, localIp: matchedIp);
            }
          } else {
            try {
              final socket = await Socket.connect(
                targetIp,
                targetPort,
                timeout: const Duration(milliseconds: 900),
              );
              await socket.close();
              AppLogger.info(
                'Windows connected to $ssid (local=$matchedIp, peer=$targetIp:$targetPort)',
              );
              succeeded = true;
              return WindowsHotspotResult(success: true, localIp: matchedIp);
            } catch (_) {
              // DHCP just finished or peer socket still warming up; keep polling.
            }
          }
        }

        await Future.delayed(const Duration(milliseconds: 500));
      }

      if (targetIp == null || targetIp.isEmpty) {
        return WindowsHotspotResult(
          success: false,
          localIp: matchedIp,
          errorMessage: 'Timed out verifying Wi-Fi connection to $ssid',
        );
      }

      if (matchedIp != null) {
        return WindowsHotspotResult(
          success: false,
          localIp: matchedIp,
          errorMessage:
              'Connected to $ssid ($matchedIp), but could not reach $targetIp:$targetPort',
        );
      }

      return WindowsHotspotResult(
        success: false,
        errorMessage: 'Timed out waiting for IP address on $ssid',
      );
    } catch (e, st) {
      AppLogger.error('WindowsHotspotService error', e, st);
      return WindowsHotspotResult(success: false, errorMessage: e.toString());
    } finally {
      if (!succeeded) {
        if (profileAdded) {
          await removeProfile(ssid);
        }
        if (connectAttempted) {
          await restorePreviousWifi();
        } else if (_activeTempSsid == ssid) {
          _activeTempSsid = null;
        }
      }
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  /// Removes the temporary WLAN profile created for a session.
  static Future<void> removeProfile(String ssid) async {
    if (!Platform.isWindows || ssid.trim().isEmpty) return;
    try {
      await Process.run('netsh', ['wlan', 'delete', 'profile', 'name=$ssid']);
    } catch (_) {}
  }

  /// Automatically reconnects Windows back to the home/router Wi-Fi SSID
  /// that was active before switching to the mobile's 5GHz network,
  /// and cleans up the temporary P2P WLAN profile.
  static Future<void> restorePreviousWifi() async {
    if (!Platform.isWindows) return;
    final tempSsid = _activeTempSsid;
    final homeSsid = _savedHomeSsid;
    _activeTempSsid = null;
    _savedHomeSsid = null;

    if (tempSsid != null) {
      await removeProfile(tempSsid);
    }

    if (homeSsid != null && homeSsid.isNotEmpty) {
      try {
        AppLogger.info('Restoring Windows Wi-Fi connection to $homeSsid...');
        await Process.run('netsh', [
          'wlan',
          'connect',
          'name=$homeSsid',
          'ssid=$homeSsid',
        ]);
      } catch (e) {
        AppLogger.warning('Could not restore Wi-Fi to $homeSsid: $e');
      }
    }
  }
}
