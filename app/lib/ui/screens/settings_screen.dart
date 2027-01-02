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
import '../../services/settings_service.dart';
import '../../services/system_share_service.dart';
import '../../domain/models/wifi_band_info.dart';
import '../../transports/lan/network_interface_helper.dart';
import '../widgets/app_ui.dart';
import 'desktop_support_screen.dart';
import 'send_picker_screen.dart';
import 'web_share_screen.dart';

/// Settings — one card of personal choices and one card of ways to get files
/// across, each row a label with its current value on the trailing edge.
/// No section headers and no descriptions: the value speaks for itself.
class SettingsScreen extends StatefulWidget {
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
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late Future<String> _saveDirFuture;

  TransferController get controller => widget.controller;
  bool get embedded => widget.embedded;

  @override
  void initState() {
    super.initState();
    _saveDirFuture = controller.storageService.getSaveDirectory();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final settings = controller.settingsService;

    return ListenableBuilder(
      listenable: Listenable.merge([settings, controller]),
      builder: (context, _) {
        final deviceName =
            controller.myDevice?.name ?? strings.unnamedDevice;
        final ip = controller.myDevice?.ipAddresses.firstOrNull;
        final themeLabel = settings.themeMode == ThemeMode.dark
            ? strings.darkTheme
            : settings.themeMode == ThemeMode.light
                ? strings.lightTheme
                : strings.systemTheme;

        final content = ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          children: [
            _buildSupportBannerCard(context, strings),
            const SizedBox(height: 16),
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
                    future: _saveDirFuture,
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
                            if (mounted) {
                              setState(() {
                                _saveDirFuture = controller.storageService
                                    .getSaveDirectory();
                              });
                            }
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

  Widget _buildSupportBannerCard(BuildContext context, AppStrings strings) {
    final primary = AppTheme.primaryOf(context);
    final container = AppTheme.primaryContainerOf(context);
    final theme = Theme.of(context);

    return AppCard(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const DesktopSupportScreen()),
      ),
      color: container.withValues(alpha: 0.4),
      borderColor: primary.withValues(alpha: 0.2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: container,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.favorite_outline_rounded,
              size: 18,
              color: primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              strings.supportTitle,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimaryOf(context),
              ),
            ),
          ),
        ],
      ),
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
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 520,
            maxHeight: (MediaQuery.sizeOf(ctx).height * 0.55).clamp(180.0, 380.0),
          ),
          child: SizedBox(
            width: double.maxFinite,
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
      const enabled = true;
      await controller.refreshPhysicalLinkInfo();
      if (!ctx.mounted) return;
      setSt(() {
        wifiEnabled = enabled;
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
    final initialIp = controller.discoveredPeers.firstOrNull?.ipAddresses.firstOrNull ?? '';
    showDialog<void>(
      context: context,
      builder: (_) => _NetworkDiagnosticsDialog(
        controller: controller,
        strings: strings,
        initialIp: initialIp,
      ),
    );
  }

  void _showSpeedTestDialog(BuildContext context, AppStrings strings) {
    final initialIp = controller.discoveredPeers.firstOrNull?.ipAddresses.firstOrNull ?? '';
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SpeedTestDialog(
        controller: controller,
        strings: strings,
        initialIp: initialIp,
      ),
    );
  }

  void _showEditDeviceNameDialog(BuildContext context, AppStrings strings) {
    showDialog<void>(
      context: context,
      builder: (_) => _EditDeviceNameDialog(
        controller: controller,
        strings: strings,
        initialName: controller.myDevice?.name ?? '',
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
  final myIp = controller.myDevice?.ipAddresses.firstOrNull;
  final parentNav = Navigator.of(context);

  await showDialog<void>(
    context: context,
    builder: (_) => _HotspotConnectDialog(
      controller: controller,
      strings: strings,
      initialIp: gateway,
      myIp: myIp,
      parentNav: parentNav,
    ),
  );
}

class _NetworkDiagnosticsDialog extends StatefulWidget {
  final TransferController controller;
  final AppStrings strings;
  final String initialIp;

  const _NetworkDiagnosticsDialog({
    required this.controller,
    required this.strings,
    required this.initialIp,
  });

  @override
  State<_NetworkDiagnosticsDialog> createState() =>
      _NetworkDiagnosticsDialogState();
}

class _NetworkDiagnosticsDialogState extends State<_NetworkDiagnosticsDialog> {
  late final TextEditingController _ipController;
  bool _checking = false;
  String? _checkedIp;
  Map<int, dynamic>? _results;

  @override
  void initState() {
    super.initState();
    _ipController = TextEditingController(text: widget.initialIp);
  }

  @override
  void dispose() {
    _ipController.dispose();
    super.dispose();
  }

  Future<void> _runCheck() async {
    if (_checking) return;
    final ip = _ipController.text.trim();
    if (ip.isEmpty) return;
    setState(() {
      _checking = true;
      _results = null;
      _checkedIp = ip;
    });
    try {
      final res = await widget.controller.testPeerPorts(ip);
      if (!mounted) return;
      setState(() {
        _results = res;
        _checking = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _results = const {};
        _checking = false;
      });
    }
  }

  Widget _line(String label, int port, dynamic r) {
    final ok = r?.reachable == true;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
            size: 18,
            color: ok ? AppTheme.successColor : AppTheme.errorColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text('$label · $port', style: const TextStyle(fontSize: 14)),
          ),
          UnitText(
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

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final results = _results;
    return PopScope(
      canPop: !_checking,
      child: AlertDialog(
        title: Text(
          results != null && _checkedIp != null
              ? _checkedIp!
              : strings.checkConnectionTitle,
          style: const TextStyle(fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (results == null) ...[
              Text(
                strings.otherDeviceIpHint,
                style:
                    const TextStyle(fontSize: 13, color: AppTheme.mutedLight),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ipController,
                autofocus: true,
                enabled: !_checking,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(hintText: '192.168.1.20'),
              ),
              if (_checking) ...[
                const SizedBox(height: 16),
                const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                ),
              ],
            ] else ...[
              _line(strings.transferLabel, 53318, results[53318]),
              _line(strings.browserLabel, 53319, results[53319]),
            ],
          ],
        ),
        actions: results == null
            ? [
                TextButton(
                  onPressed: _checking ? null : () => Navigator.pop(context),
                  child: Text(strings.cancel),
                ),
                ElevatedButton(
                  onPressed: _checking ? null : _runCheck,
                  child: Text(strings.checkBtn),
                ),
              ]
            : [
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(strings.done),
                ),
              ],
      ),
    );
  }
}

class _SpeedTestDialog extends StatefulWidget {
  final TransferController controller;
  final AppStrings strings;
  final String initialIp;

  const _SpeedTestDialog({
    required this.controller,
    required this.strings,
    required this.initialIp,
  });

  @override
  State<_SpeedTestDialog> createState() => _SpeedTestDialogState();
}

class _SpeedTestDialogState extends State<_SpeedTestDialog> {
  late final TextEditingController _ipController;
  bool _isTesting = false;
  double? _resultMbSec;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _ipController = TextEditingController(text: widget.initialIp);
  }

  @override
  void dispose() {
    _ipController.dispose();
    super.dispose();
  }

  Future<void> _startTest() async {
    if (_isTesting) return;
    final ip = _ipController.text.trim();
    if (ip.isEmpty) return;
    setState(() {
      _isTesting = true;
      _errorMessage = null;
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
      final speed = await widget.controller.runLinkSpeedTest(target);
      if (!mounted) return;
      setState(() {
        _isTesting = false;
        _resultMbSec = speed;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTesting = false;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    return PopScope(
      canPop: !_isTesting,
      child: AlertDialog(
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
              style: const TextStyle(fontSize: 13, color: AppTheme.mutedLight),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _ipController,
              textDirection: TextDirection.ltr,
              enabled: !_isTesting,
              decoration: const InputDecoration(hintText: '192.168.1.20'),
            ),
            if (_isTesting) ...[
              const SizedBox(height: 18),
              const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
            ],
            if (_resultMbSec != null) ...[
              const SizedBox(height: 18),
              UnitText(
                '${_resultMbSec!.toStringAsFixed(1)} MB/s · '
                '${(_resultMbSec! * 8).toStringAsFixed(0)} Mbps',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primaryColor,
                ),
              ),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 14),
              Text(
                _errorMessage!,
                style: const TextStyle(
                  color: AppTheme.errorColor,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _isTesting ? null : () => Navigator.pop(context),
            child: Text(strings.close),
          ),
          if (!_isTesting && _resultMbSec == null)
            ElevatedButton(
              onPressed: _startTest,
              child: Text(strings.startBtn),
            ),
        ],
      ),
    );
  }
}

class _EditDeviceNameDialog extends StatefulWidget {
  final TransferController controller;
  final AppStrings strings;
  final String initialName;

  const _EditDeviceNameDialog({
    required this.controller,
    required this.strings,
    required this.initialName,
  });

  @override
  State<_EditDeviceNameDialog> createState() => _EditDeviceNameDialogState();
}

class _EditDeviceNameDialogState extends State<_EditDeviceNameDialog> {
  late final TextEditingController _textController;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final newName = _textController.text.trim();
    if (newName.isEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.controller.updateDeviceName(newName);
      if (!mounted) return;
      Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    return AlertDialog(
      title: Text(
        strings.deviceNameTitle,
        style: const TextStyle(fontSize: 17),
      ),
      content: TextField(
        controller: _textController,
        autofocus: true,
        enabled: !_saving,
        decoration: const InputDecoration(hintText: 'Omda'),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: Text(strings.save),
        ),
      ],
    );
  }
}

class _HotspotConnectDialog extends StatefulWidget {
  final TransferController controller;
  final AppStrings strings;
  final String initialIp;
  final String? myIp;
  final NavigatorState parentNav;

  const _HotspotConnectDialog({
    required this.controller,
    required this.strings,
    required this.initialIp,
    required this.myIp,
    required this.parentNav,
  });

  @override
  State<_HotspotConnectDialog> createState() => _HotspotConnectDialogState();
}

class _HotspotConnectDialogState extends State<_HotspotConnectDialog> {
  late final TextEditingController _ipController;

  @override
  void initState() {
    super.initState();
    _ipController = TextEditingController(text: widget.initialIp);
  }

  @override
  void dispose() {
    _ipController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final myIp = widget.myIp;
    return AlertDialog(
      title: Text(strings.directConnect, style: const TextStyle(fontSize: 17)),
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
            controller: _ipController,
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
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        ElevatedButton(
          onPressed: () {
            final ip = _ipController.text.trim();
            if (ip.isEmpty) return;
            Navigator.pop(context);
            if (!widget.parentNav.mounted) return;
            widget.parentNav.push(
              MaterialPageRoute(
                builder: (_) => SendPickerScreen(
                  controller: widget.controller,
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
    );
  }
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
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 340,
            maxHeight: (MediaQuery.sizeOf(ctx).height * 0.55).clamp(160.0, 420.0),
          ),
          child: SingleChildScrollView(
            child: SizedBox(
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
