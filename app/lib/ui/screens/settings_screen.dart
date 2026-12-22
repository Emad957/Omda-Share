import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/logger.dart';
import '../../domain/models/device_info.dart';
import '../../domain/models/wifi_band_info.dart';
import '../../services/settings_service.dart';
import '../../services/system_share_service.dart';
import '../../transports/lan/network_interface_helper.dart';
import '../widgets/app_ui.dart';
import 'send_picker_screen.dart';
import 'web_share_screen.dart';

/// Settings — one card of personal choices and one card of ways to get files
/// across, each row a label with its current value on the trailing edge.
/// No section headers and no descriptions: the value speaks for itself.
class SettingsScreen extends StatelessWidget {
  final TransferController controller;

  /// When true the screen is rendered inside [MainShell] and draws its own
  /// large header instead of a Material [AppBar].
  final bool embedded;

  const SettingsScreen({
    super.key,
    required this.controller,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final settings = controller.settingsService;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final deviceName =
            controller.myDevice?.name ?? strings.unnamedDevice;
        final ip = controller.myDevice?.ipAddresses.isNotEmpty == true
            ? controller.myDevice!.ipAddresses.first
            : null;
        final themeLabel = settings.themeMode == ThemeMode.dark
            ? strings.darkTheme
            : settings.themeMode == ThemeMode.light
                ? strings.lightTheme
                : strings.systemTheme;

        final content = ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          children: [
            AppCard(
              padding: EdgeInsets.zero,
              clip: true,
              child: Column(
                children: [
                  AppRow(
                    leading: const AppAvatar(
                      child: Icon(Icons.badge_outlined, size: 19),
                    ),
                    title: strings.myDevice,
                    trailingText: deviceName,
                    onTap: () => _showEditDeviceNameDialog(context, strings),
                  ),
                  AppRow(
                    leading: const AppAvatar(
                      child: Icon(Icons.translate_rounded, size: 19),
                    ),
                    title: strings.language,
                    trailingText: settings.locale == null
                        ? '${strings.systemTheme} (${strings.currentLanguageName})'
                        : strings.currentLanguageName,
                    onTap: () => _showLanguageDialog(context, settings, strings),
                  ),
                  AppRow(
                    leading: const AppAvatar(
                      child: Icon(Icons.palette_outlined, size: 19),
                    ),
                    title: strings.theme,
                    trailingText: themeLabel,
                    onTap: () => _showThemeDialog(context, settings, strings),
                  ),
                  FutureBuilder<String>(
                    future: controller.storageService.getSaveDirectory(),
                    builder: (context, snapshot) {
                      final dir = snapshot.data ?? 'Downloads/OmdaShare';
                      return AppRow(
                        leading: const AppAvatar(
                          child: Icon(Icons.folder_open_outlined, size: 19),
                        ),
                        title: strings.storageLocation,
                        subtitle: dir,
                        onTap: () async {
                          final selected = await FilePickerPlatform.instance
                              .getDirectoryPath();
                          if (selected != null) {
                            await controller.updateSaveDirectory(selected);
                          }
                        },
                      );
                    },
                  ),
                  AppRow(
                    last: true,
                    leading: const AppAvatar(
                      child: Icon(Icons.verified_user_outlined, size: 19),
                    ),
                    title: strings.trustedDevices,
                    trailingText: '${settings.trustedDeviceIds.length}',
                    onTap: () =>
                        showTrustedDevicesDialog(context, controller, strings),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            AppCard(
              padding: EdgeInsets.zero,
              clip: true,
              child: Column(
                children: [
                  AppRow(
                    leading: const AppAvatar(
                      child: Icon(Icons.public_rounded, size: 19),
                    ),
                    title: strings.webShare,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => WebShareScreen(controller: controller),
                      ),
                    ),
                  ),
                  AppRow(
                    leading: const AppAvatar(
                      child: Icon(Icons.wifi_tethering_rounded, size: 19),
                    ),
                    title: strings.hotspotIp,
                    trailingText: ip,
                    onTap: () => showHotspotConnectSheet(context, controller),
                  ),
                  AppRow(
                    leading: const AppAvatar(
                      child: Icon(Icons.network_check_rounded, size: 19),
                    ),
                    title: strings.testConnection,
                    onTap: () => _showNetworkDiagnosticsDialog(context, strings),
                  ),
                  AppRow(
                    leading: const AppAvatar(
                      child: Icon(Icons.speed_rounded, size: 19),
                    ),
                    title: strings.networkBenchmark,
                    onTap: () => _showSpeedTestDialog(context, strings),
                  ),
                  AppRow(
                    leading: const AppAvatar(
                      child: Icon(Icons.wifi_find_rounded, size: 19),
                    ),
                    title: strings.check5GhzSupport,
                    onTap: () => _show5GhzCheckDialog(context, strings),
                  ),
                  AppRow(
                    leading: const AppAvatar(
                      child: Icon(Icons.terminal_rounded, size: 19),
                    ),
                    title: strings.logsTitle,
                    onTap: () => _showLogsDialog(context, strings),
                  ),
                  if (Platform.isWindows) ...[
                    StatefulBuilder(
                      builder: (context, setRowState) {
                        final registered =
                            SystemShareService.isWindowsContextMenuRegistered();
                        return AppRow(
                          leading: const AppAvatar(
                            child: Icon(Icons.mouse_rounded, size: 19),
                          ),
                          title: strings.windowsRightClickMenu,
                          trailingText: registered
                              ? strings.enabled
                              : strings.off,
                          onTap: () async {
                            final ok = registered
                                ? await SystemShareService.unregisterWindowsContextMenu()
                                : await SystemShareService.registerWindowsContextMenu();
                            if (!context.mounted) return;
                            setRowState(() {});
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  strings.windowsRightClickToast(registered, ok),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                    StatefulBuilder(
                      builder: (context, setRowState) {
                        final registered =
                            SystemShareService.isWindowsSendToRegistered();
                        return AppRow(
                          leading: const AppAvatar(
                            child: Icon(Icons.send_to_mobile_rounded, size: 19),
                          ),
                          title: strings.windowsSendToMenu,
                          trailingText: registered
                              ? strings.enabled
                              : strings.off,
                          onTap: () async {
                            final ok = registered
                                ? await SystemShareService.unregisterWindowsSendTo()
                                : await SystemShareService.registerWindowsSendTo();
                            if (!context.mounted) return;
                            setRowState(() {});
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  strings.windowsSendToToast(registered, ok),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                  AppRow(
                    last: true,
                    leading: const AppAvatar(
                      child: Icon(Icons.privacy_tip_outlined, size: 19),
                    ),
                    title: strings.aboutPrivacy,
                    onTap: () => _showAboutDialog(context, strings),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Center(
              child: Text(
                '${strings.appName} · ${AppConstants.appVersion}',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondaryOf(context),
                ),
              ),
            ),
          ],
        );

        if (embedded) {
          return Scaffold(
            body: SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Column(
                    children: [
                      AppHeader(title: strings.settings),
                      Expanded(child: content),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(title: Text(strings.settings)),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: content,
            ),
          ),
        );
      },
    );
  }

  void _showAboutDialog(BuildContext context, AppStrings strings) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          '${strings.appName} · v${AppConstants.appVersion}',
          style: const TextStyle(fontSize: 17),
        ),
        content: Text(
          strings.aboutBody,
          style: const TextStyle(fontSize: 13.5, height: 1.55),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.done),
          ),
        ],
      ),
    );
  }

  // ── Sheets ───────────────────────────────────────────────────────────

  void _showLogsDialog(BuildContext context, AppStrings strings) {
    final recentLogs = AppLogger.getRecentLogs(500);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Expanded(
              child: Text(strings.logsTitle,
                  style: const TextStyle(fontSize: 17)),
            ),
            IconButton(
              icon: const Icon(Icons.copy_rounded, size: 20),
              tooltip: strings.copyLogs,
              onPressed: () async {
                final fullLogs = await AppLogger.getAllLogsAsString();
                await Clipboard.setData(ClipboardData(text: fullLogs));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text(strings.logsCopied)),
                  );
                }
              },
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          height: 380,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (AppLogger.logFilePath != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SelectableText(
                    AppLogger.logFilePath!,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141414),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: ListView.builder(
                    itemCount: recentLogs.length,
                    itemBuilder: (context, i) {
                      final entry = recentLogs[i];
                      final isErr = entry.level == LogLevel.error;
                      return Text(
                        entry.format(),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: isErr
                              ? Colors.redAccent
                              : Colors.greenAccent.shade400,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.done),
          ),
        ],
      ),
    );
  }

  void _show5GhzCheckDialog(BuildContext context, AppStrings strings) {
    bool isChecking = true;
    bool wifiEnabled = true;
    bool started = false;
    WifiBandInfo? info;

    Future<void> runCheck(StateSetter setSt, BuildContext ctx) async {
      setSt(() => isChecking = true);
      await controller.refreshPhysicalLinkInfo();
      if (!ctx.mounted) return;
      setSt(() {
        wifiEnabled = true;
        info = controller.wifiBandInfo;
        isChecking = false;
      });
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSt) {
          if (!started) {
            started = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted) runCheck(setSt, ctx);
            });
          }

          Widget detailRow(String label, String value) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppTheme.mutedLight,
                      ),
                    ),
                  ),
                  UnitText(
                    value,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
          }

          final currentInfo = info;
          final bandLower = (currentInfo?.band ?? '').toLowerCase();
          final hasKnownBand = bandLower.isNotEmpty && bandLower != 'unknown';
          final bandText = hasKnownBand
              ? (currentInfo!.frequencyMhz > 0
                  ? '${currentInfo.band} · ${currentInfo.frequencyMhz} MHz'
                  : currentInfo.band)
              : '—';

          Widget body;
          if (isChecking) {
            body = Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    strings.checking5Ghz,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ],
              ),
            );
          } else if (currentInfo == null) {
            body = Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  color: AppTheme.warningColor,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    strings.check5GhzUnavailable,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ],
            );
          } else if (!wifiEnabled && !currentInfo.supports5Ghz) {
            body = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.wifi_off_rounded,
                  color: AppTheme.warningColor,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    strings.enableWifiToCheck5Ghz,
                    style: const TextStyle(fontSize: 13.5, height: 1.4),
                  ),
                ),
              ],
            );
          } else {
            final supported = currentInfo.supports5Ghz;
            body = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      supported
                          ? Icons.check_circle_rounded
                          : Icons.cancel_rounded,
                      color: supported
                          ? AppTheme.successColor
                          : AppTheme.errorColor,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        supported
                            ? strings.supports5GhzYes
                            : strings.supports5GhzNo,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: supported
                              ? AppTheme.successColor
                              : AppTheme.errorColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                detailRow(strings.currentBandLabel, bandText),
                if (currentInfo.linkSpeedMbps > 0)
                  detailRow(
                    strings.linkSpeedLabel,
                    '${currentInfo.linkSpeedMbps} Mbps',
                  ),
                if (supported &&
                    !currentInfo.is5Ghz &&
                    bandLower.replaceAll(' ', '') == '2.4ghz') ...[
                  const SizedBox(height: 10),
                  Text(
                    strings.supports5GhzOn24Note,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.warningColor,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            );
          }

          return AlertDialog(
            title: Text(
              strings.check5GhzSupport,
              style: const TextStyle(fontSize: 17),
            ),
            content: body,
            actions: [
              TextButton(
                onPressed: isChecking ? null : () => runCheck(setSt, ctx),
                child: Text(strings.recheckBtn),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(strings.done),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showNetworkDiagnosticsDialog(
      BuildContext context, AppStrings strings) {
    final ipController = TextEditingController(
      text: controller.discoveredPeers.isNotEmpty
          ? controller.discoveredPeers.first.ipAddresses.first
          : '',
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.checkConnectionTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.otherDeviceIpHint,
              style: const TextStyle(fontSize: 13, color: AppTheme.mutedLight),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ipController,
              autofocus: true,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: '192.168.1.20'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.cancel),
          ),
          ElevatedButton(
            onPressed: () async {
              final ip = ipController.text.trim();
              if (ip.isEmpty) return;
              Navigator.pop(ctx);
              final results = await controller.testPeerPorts(ip);
              if (!context.mounted) return;
              await showDialog<void>(
                context: context,
                builder: (c) {
                  final p1 = results[53318];
                  final p2 = results[53319];
                  Widget line(String label, int port, dynamic r) {
                    final ok = r?.reachable == true;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            ok
                                ? Icons.check_circle_rounded
                                : Icons.cancel_rounded,
                            size: 18,
                            color: ok
                                ? AppTheme.successColor
                                : AppTheme.errorColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text('$label · $port',
                                style: const TextStyle(fontSize: 14)),
                          ),
                          Text(
                            ok ? '${r?.latencyMs ?? 0} ms' : '—',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.mutedLight,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return AlertDialog(
                    title: Text(ip, style: const TextStyle(fontSize: 16)),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        line(strings.transferLabel, 53318, p1),
                        line(strings.browserLabel, 53319, p2),
                      ],
                    ),
                    actions: [
                      ElevatedButton(
                        onPressed: () => Navigator.pop(c),
                        child: Text(strings.done),
                      ),
                    ],
                  );
                },
              );
            },
            child: Text(strings.checkBtn),
          ),
        ],
      ),
    );
  }

  void _showSpeedTestDialog(BuildContext context, AppStrings strings) {
    final ipController = TextEditingController();
    if (controller.discoveredPeers.isNotEmpty) {
      ipController.text = controller.discoveredPeers.first.ipAddresses.first;
    }

    bool isTesting = false;
    double? resultMbSec;
    String? errorMessage;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSt) {
          return AlertDialog(
            title: Text(
              strings.networkBenchmark,
              style: const TextStyle(fontSize: 17),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.benchmarkSubtitle,
                  style: const TextStyle(
                      fontSize: 13, color: AppTheme.mutedLight),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ipController,
                  textDirection: TextDirection.ltr,
                  enabled: !isTesting,
                  decoration: const InputDecoration(hintText: '192.168.1.20'),
                ),
                if (isTesting) ...[
                  const SizedBox(height: 18),
                  const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  ),
                ],
                if (resultMbSec != null) ...[
                  const SizedBox(height: 18),
                  UnitText(
                    '${resultMbSec!.toStringAsFixed(1)} MB/s · '
                    '${(resultMbSec! * 8).toStringAsFixed(0)} Mbps',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                ],
                if (errorMessage != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    errorMessage!,
                    style: const TextStyle(
                        color: AppTheme.errorColor, fontSize: 12),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: isTesting ? null : () => Navigator.pop(ctx),
                child: Text(strings.close),
              ),
              if (!isTesting && resultMbSec == null)
                ElevatedButton(
                  onPressed: () async {
                    final ip = ipController.text.trim();
                    if (ip.isEmpty) return;
                    setSt(() {
                      isTesting = true;
                      errorMessage = null;
                    });
                    try {
                      final target = DeviceInfo(
                        id: 'speed_test_target',
                        name: 'Peer',
                        deviceType: DeviceType.unknown,
                        ipAddresses: [ip],
                        port: AppConstants.defaultTransferPort,
                        os: 'unknown',
                      );
                      final speed = await controller.runLinkSpeedTest(target);
                      setSt(() {
                        isTesting = false;
                        resultMbSec = speed;
                      });
                    } catch (e) {
                      setSt(() {
                        isTesting = false;
                        errorMessage = e.toString();
                      });
                    }
                  },
                  child: Text(strings.startBtn),
                ),
            ],
          );
        },
      ),
    );
  }

  void _showEditDeviceNameDialog(BuildContext context, AppStrings strings) {
    final textController =
        TextEditingController(text: controller.myDevice?.name);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.deviceNameTitle,
            style: const TextStyle(fontSize: 17)),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Omda',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.cancel),
          ),
          ElevatedButton(
            onPressed: () async {
              final newName = textController.text.trim();
              if (newName.isEmpty) return;
              await controller.deviceInfoService.updateCustomName(newName);
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
            },
            child: Text(strings.save),
          ),
        ],
      ),
    );
  }

  void _showThemeDialog(
      BuildContext context, SettingsService settings, AppStrings strings) {
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(strings.theme),
        children: [
          SimpleDialogOption(
            onPressed: () {
              settings.setThemeMode(ThemeMode.system);
              Navigator.pop(ctx);
            },
            child: Text(strings.systemTheme),
          ),
          SimpleDialogOption(
            onPressed: () {
              settings.setThemeMode(ThemeMode.light);
              Navigator.pop(ctx);
            },
            child: Text(strings.lightTheme),
          ),
          SimpleDialogOption(
            onPressed: () {
              settings.setThemeMode(ThemeMode.dark);
              Navigator.pop(ctx);
            },
            child: Text(strings.darkTheme),
          ),
        ],
      ),
    );
  }

  void _showLanguageDialog(
      BuildContext context, SettingsService settings, AppStrings strings) {
    final currentCode = settings.locale?.languageCode;
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(strings.language),
        children: [
          SimpleDialogOption(
            onPressed: () {
              settings.setLocale(null);
              Navigator.pop(ctx);
            },
            child: Row(
              children: [
                Expanded(child: Text(strings.systemTheme)),
                if (currentCode == null)
                  const Icon(Icons.check_rounded,
                      size: 18, color: AppTheme.primaryColor),
              ],
            ),
          ),
          for (final lang in AppStrings.supportedLanguages)
            SimpleDialogOption(
              onPressed: () {
                settings.setLocale(lang.locale);
                Navigator.pop(ctx);
              },
              child: Row(
                children: [
                  Expanded(child: Text(lang.nativeName)),
                  if (currentCode == lang.code)
                    const Icon(Icons.check_rounded,
                        size: 18, color: AppTheme.primaryColor),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Ask for the other device's address and jump to picking files for it. The
/// fallback when a hotspot or guest network blocks broadcast discovery.
Future<void> showHotspotConnectSheet(
  BuildContext context,
  TransferController controller,
) async {
  final gateway =
      await NetworkInterfaceHelper.getDefaultGatewayIPv4() ?? '';
  if (!context.mounted) return;
  final strings = AppStrings.of(context);
  final myIp = controller.myDevice?.ipAddresses.isNotEmpty == true
      ? controller.myDevice!.ipAddresses.first
      : null;
  final ipController = TextEditingController(text: gateway);

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(strings.directConnect,
          style: const TextStyle(fontSize: 17)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (myIp != null) ...[
            Text(
              strings.thisDeviceIp(myIp),
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.mutedLight,
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: ipController,
            autofocus: true,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: strings.otherDeviceIpHint,
              hintText: '192.168.1.20',
              helperText: strings.foundInSettingsHint,
              helperMaxLines: 2,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(strings.cancel),
        ),
        ElevatedButton(
          onPressed: () {
            final ip = ipController.text.trim();
            if (ip.isEmpty) return;
            Navigator.pop(ctx);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SendPickerScreen(
                  controller: controller,
                  preSelectedPeer: DeviceInfo(
                    id: 'manual_$ip',
                    name: ip,
                    deviceType: DeviceType.phone,
                    ipAddresses: [ip],
                    port: AppConstants.defaultTransferPort,
                    os: 'unknown',
                  ),
                ),
              ),
            );
          },
          child: Text(strings.connectBtn),
        ),
      ],
    ),
  );
}

/// Auto-accept toggle plus the paired devices, with a way to forget each one.
void showTrustedDevicesDialog(
  BuildContext context,
  TransferController controller,
  AppStrings strings,
) {
  final settings = controller.settingsService;
  showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(strings.trustedDevices,
            style: const TextStyle(fontSize: 17)),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.autoAcceptTrusted,
                onChanged: (v) {
                  settings.setAutoAcceptTrusted(v);
                  setLocal(() {});
                },
                title: Text(
                  strings.alwaysAcceptFromDevice,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              if (settings.trustedDeviceIds.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    strings.noTrustedDevices,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppTheme.mutedLight,
                    ),
                  ),
                )
              else
                for (final id in settings.trustedDeviceIds)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(id, style: const TextStyle(fontSize: 13)),
                    trailing: IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        settings.removeTrustedDevice(id);
                        setLocal(() {});
                      },
                    ),
                  ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.done),
          ),
        ],
      ),
    ),
  );
}
