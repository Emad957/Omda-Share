import 'dart:io';
import 'package:flutter/material.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/utils.dart';
import '../../domain/models/device_info.dart';
import '../../domain/models/transfer_session.dart';
import '../../services/windows_firewall_service.dart';
import '../dialogs/clipboard_beam_sheet.dart';
import '../dialogs/connect_guide_sheet.dart';
import '../dialogs/inbound_approval_dialog.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_ui.dart';
import 'paired_session_screen.dart';
import 'preparations_screen.dart';
import 'receive_qr_screen.dart';
import 'send_picker_screen.dart';
import 'transfer_screen.dart';
import 'web_share_screen.dart';

/// Home — the design's opening screen: the title, two stacked action tiles
/// (send / receive) and the list of devices around you. Everything else in
/// the app lives one level deeper so this page stays quiet.
class HomeScreen extends StatefulWidget {
  final TransferController controller;

  const HomeScreen({super.key, required this.controller});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  bool _firewallConfigured = true;
  bool _checkingFirewall = false;

  /// Guards against re-showing the approval dialog on every rebuild.
  bool _approvalDialogShown = false;

  late final AnimationController _heroAnim;
  late final Animation<double> _heroFade;

  @override
  void initState() {
    super.initState();
    _heroAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _heroFade = CurvedAnimation(parent: _heroAnim, curve: Curves.easeOut);
    _heroAnim.forward();
    _checkWindowsFirewall();
  }

  @override
  void dispose() {
    _heroAnim.dispose();
    super.dispose();
  }

  Future<void> _checkWindowsFirewall() async {
    if (Platform.isWindows) {
      final configured = await WindowsFirewallService.isFirewallConfigured();
      if (mounted) setState(() => _firewallConfigured = configured);
    }
  }

  Future<void> _fixWindowsFirewall() async {
    setState(() => _checkingFirewall = true);
    await WindowsFirewallService.addFirewallRulesElevated();
    final configured = await WindowsFirewallService.isFirewallConfigured();
    if (!mounted) return;
    setState(() {
      _firewallConfigured = configured;
      _checkingFirewall = false;
    });
    final s = AppStrings.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          configured ? s.firewallRulesApplied : s.firewallManualHint,
        ),
      ),
    );
  }

  void _openSend() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SendPickerScreen(controller: widget.controller),
      ),
    );
  }

  void _openReceive() {
    PreparationsScreen.proceed(
      context: context,
      isSender: false,
      onReadyBuilder: () => ReceiveQrScreen(controller: widget.controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (widget.controller.hasPendingApproval &&
            widget.controller.pendingManifest != null &&
            !_approvalDialogShown) {
          _approvalDialogShown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            InboundApprovalDialog.show(
              context,
              widget.controller,
              widget.controller.pendingManifest!,
            ).whenComplete(() {
              if (mounted) setState(() => _approvalDialogShown = false);
            });
          });
        } else if (!widget.controller.hasPendingApproval) {
          _approvalDialogShown = false;
        }

        // Someone scanned our QR and is waiting for us to send them files.
        // The controller prompts from the root navigator so this works from
        // any screen, including the QR dialog itself.
        final activeSession = widget.controller.activeSession;
        final peers = widget.controller.discoveredPeers;

        return Scaffold(
          backgroundColor:
              isDark ? AppTheme.darkBackground : AppTheme.bgLight,
          body: SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: AppLayout.maxContentWidth),
                child: FadeTransition(
                  opacity: _heroFade,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('OmdaShare',
                            style: theme.textTheme.headlineMedium),

                        if (Platform.isAndroid || Platform.isIOS) ...[
                          const SizedBox(height: 24),
                          // ── Send / Receive side by side (Mobile) ──────
                          Row(
                            children: [
                              Expanded(
                                child: AppActionTile(
                                  label: strings.send,
                                  filled: true,
                                  height: 150,
                                  fontSize: 24,
                                  iconAsset: 'assets/images/send_icon.svg',
                                  onTap: _openSend,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: AppActionTile(
                                  label: strings.receive,
                                  filled: false,
                                  height: 150,
                                  fontSize: 24,
                                  iconAsset: 'assets/images/receive_icon.svg',
                                  onTap: _openReceive,
                                ),
                              ),
                            ],
                          ),
                        ],

                        // ── Only shown when something needs attention ───
                        if (Platform.isWindows && !_firewallConfigured) ...[
                          const SizedBox(height: 12),
                          _NoticeRow(
                            icon: Icons.shield_outlined,
                            text: strings.firewallHidingPc,
                            actionLabel: strings.allow,
                            busy: _checkingFirewall,
                            onAction: _fixWindowsFirewall,
                          ),
                        ],
                        if (activeSession != null) ...[
                          const SizedBox(height: 12),
                          _ActiveTransferRow(
                            session: activeSession,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    TransferScreen(controller: widget.controller),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 26),

                        // ── Nearby ──────────────────────────────────────
                        AppSectionTitle(
                          strings.nearbyTitle,
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceVariantOf(context),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              strings.sameWifiOrHotspot,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: AppTheme.textSecondaryOf(context),
                              ),
                            ),
                          ),
                        ),
                        if (peers.isEmpty)
                          _SearchingRow(
                            label: strings.searchingPeers,
                            helpLabel: strings.cannotFindIt,
                            onHelp: () => showConnectGuideSheet(context),
                          )
                        else
                          AppCard(
                            padding: EdgeInsets.zero,
                            clip: true,
                            child: Column(
                              children: [
                                for (var i = 0; i < peers.length; i++)
                                  AppRow(
                                    leading: AppAvatar(
                                      child: DeviceSvgIcon(
                                        deviceType: peers[i].deviceType,
                                      ),
                                    ),
                                    title: peers[i].name,
                                    subtitle: peers[i].deviceType ==
                                            DeviceType.phone
                                        ? strings.phone
                                        : strings.computer,
                                    last: i == peers.length - 1,
                                    onTap: () => PairRoomCoordinator.connectAndEnterRoom(
                                      context,
                                      widget.controller,
                                      peers[i],
                                    ),
                                    onLongPress: () =>
                                        _testPeerReachability(peers[i]),
                                  ),
                              ],
                            ),
                          ),

                        const SizedBox(height: 12),

                        // ── Web share & clipboard beam ─────────────────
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
                                subtitle: strings.webShareTagline,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        WebShareScreen(controller: widget.controller),
                                  ),
                                ),
                              ),
                              AppRow(
                                last: true,
                                leading: const AppAvatar(
                                  child: Icon(Icons.content_paste_go_rounded, size: 19),
                                ),
                                title: strings.clipboardShare,
                                subtitle: strings.clipboardTagline,
                                onTap: () => ClipboardBeamSheet.show(
                                  context,
                                  widget.controller,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _testPeerReachability(DeviceInfo peer) async {
    final ip = peer.ipAddresses.isNotEmpty ? peer.ipAddresses.first : '127.0.0.1';
    final s = AppStrings.of(context);
    final results = await widget.controller.testPeerPorts(ip);
    if (!mounted) return;
    final p53318 = results[53318];
    final p53319 = results[53319];

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.checkPeerTitle(peer.name)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _PortLine(label: s.transferLabel, port: 53318, result: p53318),
            const SizedBox(height: 12),
            _PortLine(label: s.browserLabel, port: 53319, result: p53319),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.done),
          ),
        ],
      ),
    );
  }
}

class _PortLine extends StatelessWidget {
  final String label;
  final int port;
  final dynamic result;

  const _PortLine({required this.label, required this.port, this.result});

  @override
  Widget build(BuildContext context) {
    final ok = result?.reachable == true;
    return Row(
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
          size: 18,
          color: ok ? AppTheme.successColor : AppTheme.errorColor,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$label · $port',
            style: const TextStyle(fontSize: 14),
          ),
        ),
        UnitText(
          ok ? '${result?.latencyMs ?? 0} ms' : '—',
          style: const TextStyle(fontSize: 13, color: AppTheme.mutedLight),
        ),
      ],
    );
  }
}

/// Slim single-line notice used for firewall / band warnings.
class _NoticeRow extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? actionLabel;
  final bool busy;
  final VoidCallback? onAction;

  const _NoticeRow({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.busy = false,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AppCard(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 10, 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppTheme.warningColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
              ),
            ),
          ),
          if (actionLabel != null)
            TextButton(
              onPressed: busy ? null : onAction,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(actionLabel!,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    );
  }
}

class _SearchingRow extends StatelessWidget {
  final String label;
  final String helpLabel;
  final VoidCallback onHelp;

  const _SearchingRow({
    required this.label,
    required this.helpLabel,
    required this.onHelp,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondaryOf(context),
              ),
            ),
          ),
          TextButton(
            onPressed: onHelp,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: Text(helpLabel, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}

class _ActiveTransferRow extends StatelessWidget {
  final TransferSession session;
  final VoidCallback onTap;

  const _ActiveTransferRow({required this.session, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final status = session.status;

    final bool running = status == TransferStatus.connecting ||
        status == TransferStatus.waitingApproval ||
        status == TransferStatus.transferring ||
        status == TransferStatus.paused;

    late final Widget leading;
    late final String label;
    Color? labelColor;

    if (running) {
      leading = const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2.2),
      );
      label = strings.transferringEllipsis;
    } else if (status == TransferStatus.completed) {
      leading = Icon(Icons.check_circle_rounded,
          size: 20, color: AppTheme.successOf(context));
      label = strings.done;
      labelColor = AppTheme.successOf(context);
    } else if (status == TransferStatus.failed) {
      leading = Icon(Icons.error_outline_rounded,
          size: 20, color: AppTheme.errorOf(context));
      label = strings.failed;
      labelColor = AppTheme.errorOf(context);
    } else {
      leading = Icon(Icons.cancel_outlined,
          size: 20, color: AppTheme.textSecondaryOf(context));
      label = strings.cancelled;
    }

    final subtitle = running
        ? '${FormatUtils.formatSpeed(session.currentSpeedBytesPerSec)} · '
            '${FormatUtils.formatBytes(session.transferredBytes)} / '
            '${FormatUtils.formatBytes(session.totalBytes)}'
        : '${strings.filesCountLabel(session.totalFiles)} · ${FormatUtils.formatBytes(session.totalBytes)}';

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 12, 14),
      borderColor: running
          ? AppTheme.primaryOf(context).withValues(alpha: 0.35)
          : null,
      child: Row(
        children: [
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: labelColor,
                  ),
                ),
                const SizedBox(height: 2),
                UnitText(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppTheme.mutedLight,
                  ),
                ),
              ],
            ),
          ),
          const AppChevron(size: 16, color: AppTheme.mutedLight),
        ],
      ),
    );
  }
}
