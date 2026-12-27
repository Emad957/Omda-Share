import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../core/logger.dart';

class WindowsFirewallService {
  static const String ruleName = 'OmdaShare Transfer TCP';
  static const String discoveryRuleName = 'OmdaShare Discovery UDP';
  static bool? _isConfiguredCached;

  static String _encodePowerShellUtf16LeBase64(String script) {
    final bytes = Uint8List(script.length * 2);
    final bd = ByteData.sublistView(bytes);
    for (var i = 0; i < script.length; i++) {
      bd.setUint16(i * 2, script.codeUnitAt(i), Endian.little);
    }
    return base64Encode(bytes);
  }

  /// Checks if Windows Defender Firewall has enabled inbound Allow rules for OmdaShare (TCP + UDP)
  static Future<bool> isFirewallConfigured() async {
    if (!Platform.isWindows) return true;
    if (_isConfiguredCached == true) return true;

    try {
      const checkScript = '''
\$tcp = Get-NetFirewallRule -DisplayName '$ruleName' -ErrorAction SilentlyContinue | Where-Object { \$_.Enabled -eq 'True' -and \$_.Action -eq 'Allow' -and \$_.Direction -eq 'Inbound' }
\$udp = Get-NetFirewallRule -DisplayName '$discoveryRuleName' -ErrorAction SilentlyContinue | Where-Object { \$_.Enabled -eq 'True' -and \$_.Action -eq 'Allow' -and \$_.Direction -eq 'Inbound' }
if (\$tcp -and \$udp) { exit 0 } else { exit 1 }
''';
      final encoded = _encodePowerShellUtf16LeBase64(checkScript);
      final res = await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded],
      ).timeout(const Duration(seconds: 10));

      final configured = res.exitCode == 0;
      if (configured) {
        _isConfiguredCached = true;
      } else {
        _isConfiguredCached = null;
      }
      return configured;
    } catch (e) {
      AppLogger.warning('Could not query Windows Firewall status: $e');
      _isConfiguredCached = null;
      return false;
    }
  }

  /// Prompts UAC elevation to automatically add the firewall rules for OmdaShare
  static Future<bool> addFirewallRulesElevated() async {
    if (!Platform.isWindows) return true;

    try {
      // Execute deletion + creation inside a single elevated PowerShell prompt
      // using UTF-16LE Base64 -EncodedCommand so nested quoting never breaks
      // and the user only sees one UAC confirmation dialog.
      const innerScript = '''
netsh advfirewall firewall delete rule name="$ruleName" | Out-Null
netsh advfirewall firewall delete rule name="$discoveryRuleName" | Out-Null
netsh advfirewall firewall add rule name="$ruleName" dir=in action=allow protocol=TCP localport=53318,53319 profile=any
if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
netsh advfirewall firewall add rule name="$discoveryRuleName" dir=in action=allow protocol=UDP localport=53317 profile=any
if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
exit 0
''';
      final encodedInner = _encodePowerShellUtf16LeBase64(innerScript);
      final outerScript = '''
try {
  \$p = Start-Process -FilePath powershell.exe -ArgumentList '-NoProfile','-NonInteractive','-EncodedCommand','$encodedInner' -Verb RunAs -Wait -PassThru -WindowStyle Hidden
  if (\$null -eq \$p) { exit 1 }
  exit \$p.ExitCode
} catch {
  exit 1
}
''';
      final encodedOuter = _encodePowerShellUtf16LeBase64(outerScript);
      final res = await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-EncodedCommand', encodedOuter],
      ).timeout(const Duration(seconds: 60));
      _isConfiguredCached = null;
      return res.exitCode == 0;
    } catch (e, st) {
      _isConfiguredCached = null;
      AppLogger.error('Failed to elevate firewall configuration', e, st);
      return false;
    }
  }
}
