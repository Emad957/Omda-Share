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

  static bool _ruleOutputLooksAllowed(String output) {
    final hasEnglishFields =
        RegExp(r'^Enabled:\s', multiLine: true).hasMatch(output) &&
        RegExp(r'^Direction:\s', multiLine: true).hasMatch(output) &&
        RegExp(r'^Action:\s', multiLine: true).hasMatch(output);

    if (!hasEnglishFields) {
      // Localized Windows output: rule exists (exitCode == 0), assume valid.
      return output.trim().isNotEmpty;
    }

    // Parse blocks separated by blank lines so a rule only passes if the same
    // block is Enabled=Yes, Direction=In, and Action=Allow.
    final blocks = output.split(RegExp(r'\r?\n\r?\n'));
    for (final block in blocks) {
      final enabled = RegExp(
        r'^Enabled:\s*Yes\b',
        multiLine: true,
        caseSensitive: false,
      ).hasMatch(block);
      final inbound = RegExp(
        r'^Direction:\s*In\b',
        multiLine: true,
        caseSensitive: false,
      ).hasMatch(block);
      final allow = RegExp(
        r'^Action:\s*Allow\b',
        multiLine: true,
        caseSensitive: false,
      ).hasMatch(block);
      if (enabled && inbound && allow) return true;
    }
    return false;
  }

  static Future<bool> _hasAllowedRule(String displayName) async {
    final res = await Process.run(
      'netsh',
      ['advfirewall', 'firewall', 'show', 'rule', 'name=$displayName'],
    ).timeout(const Duration(seconds: 5));

    if (res.exitCode != 0) return false;
    final out = (res.stdout ?? '').toString();
    return _ruleOutputLooksAllowed(out);
  }

  /// Checks if Windows Defender Firewall has enabled inbound Allow rules for OmdaShare (TCP + UDP).
  ///
  /// Uses `netsh advfirewall` directly instead of `Get-NetFirewallRule`, which
  /// is slower and can return empty results on some Windows configurations.
  static Future<bool> isFirewallConfigured() async {
    if (!Platform.isWindows) return true;
    if (_isConfiguredCached == true) return true;

    try {
      final results = await Future.wait([
        _hasAllowedRule(ruleName),
        _hasAllowedRule(discoveryRuleName),
      ]);
      final configured = results[0] && results[1];
      _isConfiguredCached = configured ? true : null;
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
