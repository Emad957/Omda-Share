import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/device_info.dart';
import '../widgets/app_ui.dart';

/// Lets the user send encrypted text, links, or clipboard contents directly
/// to any discovered nearby device without creating a file.
class ClipboardBeamSheet extends StatefulWidget {
  final TransferController controller;
  final String? initialText;
  final DeviceInfo? targetPeer;

  const ClipboardBeamSheet({
    super.key,
    required this.controller,
    this.initialText,
    this.targetPeer,
  });

  static Future<void> show(
    BuildContext context,
    TransferController controller, {
    String? initialText,
    DeviceInfo? targetPeer,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ClipboardBeamSheet(
        controller: controller,
        initialText: initialText,
        targetPeer: targetPeer,
      ),
    );
  }

  @override
  State<ClipboardBeamSheet> createState() => _ClipboardBeamSheetState();
}

class _ClipboardBeamSheetState extends State<ClipboardBeamSheet> {
  late final TextEditingController _textController;
  String? _sendingPeerId;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.initialText ?? '');
    if ((widget.initialText ?? '').isEmpty) {
      _prefillFromClipboard();
    }
  }

  Future<void> _prefillFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final txt = data?.text?.trim();
      if (mounted && txt != null && txt.isNotEmpty && _textController.text.isEmpty) {
        _textController.text = txt;
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _sendTo(DeviceInfo peer) async {
    final text = _textController.text.trim();
    final strings = AppStrings.of(context);
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.enterOrPasteText),
        ),
      );
      return;
    }

    setState(() => _sendingPeerId = peer.id);
    final ok = await widget.controller.sendClipboardText(peer, text);
    if (!mounted) return;
    setState(() => _sendingPeerId = null);

    if (ok) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.sentTextTo(peer.name)),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.failedTextTo(peer.name)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final peers = widget.targetPeer != null
                  ? <DeviceInfo>[widget.targetPeer!]
                  : widget.controller.discoveredPeers;

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.clipboardShare,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          try {
                            final data =
                                await Clipboard.getData(Clipboard.kTextPlain);
                            if (!mounted) return;
                            final txt = data?.text;
                            if (txt != null && txt.isNotEmpty) {
                              _textController.text = txt;
                            }
                          } catch (_) {}
                        },
                        icon: const Icon(Icons.paste_rounded, size: 17),
                        label: Text(strings.paste),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _textController,
                            minLines: 2,
                            maxLines: 5,
                            decoration: InputDecoration(
                              hintText: strings.clipboardInputHint,
                            ),
                          ),
                          const SizedBox(height: 16),
                          AppSectionTitle(strings.sendToNearbyDevice),
                          if (peers.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Text(
                                strings.searchingPeers,
                                style: theme.textTheme.bodySmall,
                              ),
                            )
                          else
                            AppCard(
                              padding: EdgeInsets.zero,
                              clip: true,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (var i = 0; i < peers.length; i++)
                                    AppRow(
                                      last: i == peers.length - 1,
                                      leading: AppAvatar(
                                        child: DeviceSvgIcon(
                                          deviceType: peers[i].deviceType,
                                        ),
                                      ),
                                      title: peers[i].name,
                                      trailing: _sendingPeerId == peers[i].id
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: AppTheme.primaryColor,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.send_rounded,
                                              size: 18,
                                              color: AppTheme.primaryColor,
                                            ),
                                      onTap: _sendingPeerId != null
                                          ? null
                                          : () => _sendTo(peers[i]),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
