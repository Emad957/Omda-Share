import 'dart:io';
import '../core/logger.dart';

class WindowsFirewallService {
  static const String ruleName = 'OmdaShare Transfer TCP';
  static const String discoveryRuleName = 'OmdaShare Discovery UDP';
  static bool? _isConfiguredCached;

  /// Checks if Windows Defender Firewall has inbound rules for OmdaShare (TCP + UDP)
  static Future<bool> isFirewallConfigured() async {
    if (!Platform.isWindows) return true;
    if (_isConfiguredCached != null) return _isConfiguredCached!;

    try {
      final tcpRes = await Process.run(
        'netsh',
        ['advfirewall', 'firewall', 'show', 'rule', 'name=$ruleName'],
      );
      final udpRes = await Process.run(
        'netsh',
        ['advfirewall', 'firewall', 'show', 'rule', 'name=$discoveryRuleName'],
      );

      final configured = tcpRes.exitCode == 0 &&
          tcpRes.stdout.toString().contains('OmdaShare') &&
          udpRes.exitCode == 0 &&
          udpRes.stdout.toString().contains('OmdaShare');
      _isConfiguredCached = configured;
      return configured;
    } catch (e) {
      AppLogger.warning('Could not query Windows Firewall status: $e');
      return false;
    }
  }

  /// Prompts UAC elevation to automatically add the firewall rules for OmdaShare
  static Future<bool> addFirewallRulesElevated() async {
    if (!Platform.isWindows) return true;

    try {
      // Execute both netsh commands inside a single elevated PowerShell prompt
      // so the user only sees one UAC confirmation dialog.
      const netshCommands =
          'netsh advfirewall firewall add rule name="OmdaShare Transfer TCP" dir=in action=allow protocol=TCP localport=53318,53319 profile=any; '
          'netsh advfirewall firewall add rule name="OmdaShare Discovery UDP" dir=in action=allow protocol=UDP localport=53317 profile=any';
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        'Start-Process powershell -ArgumentList \'-NoProfile -Command "$netshCommands"\' -Verb RunAs -Wait -WindowStyle Hidden',
      ]);
      _isConfiguredCached = null;
      return res.exitCode == 0;
    } catch (e, st) {
      AppLogger.error('Failed to elevate firewall configuration', e, st);
      return false;
    }
  }
}
