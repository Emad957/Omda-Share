import 'dart:async';
import 'package:flutter/material.dart';
import '../../controllers/transfer_controller.dart';
import '../../domain/models/file_metadata.dart';
import '../../services/system_share_service.dart';
import '../dialogs/clipboard_beam_sheet.dart';
import '../widgets/app_ui.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'radar_discovery_screen.dart';
import 'settings_screen.dart';

/// Root shell that hosts the three primary tabs behind a persistent
/// bottom navigation bar, matching the OmdaShare mobile design.
class MainShell extends StatefulWidget {
  final TransferController controller;
  final SharedPayload? initialSharedPayload;

  const MainShell({
    super.key,
    required this.controller,
    this.initialSharedPayload,
  });

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    SystemShareService.listenForIncomingShares((payload) {
      if (!mounted) return;
      _handleSharedPayload(payload);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.initialSharedPayload != null &&
          !widget.initialSharedPayload!.isEmpty) {
        _handleSharedPayload(widget.initialSharedPayload!);
      }
    });
  }

  Future<void> _handleSharedPayload(SharedPayload payload) async {
    if (payload.files.isNotEmpty || payload.rawPaths.isNotEmpty) {
      final previousFiles =
          List<FileMetadata>.from(widget.controller.selectedFiles);
      widget.controller.clearSelectedFiles();
      if (payload.files.isNotEmpty) {
        widget.controller.addFiles(payload.files);
      }
      if (payload.rawPaths.isNotEmpty) {
        await widget.controller.addPathsFromSystem(payload.rawPaths);
      }
      if (widget.controller.selectedFiles.isEmpty) {
        if (previousFiles.isNotEmpty) {
          widget.controller.addFiles(previousFiles);
        }
        return;
      }
      if (!mounted) return;
      if (widget.controller.isInPairedSession &&
          widget.controller.pairedPeer != null) {
        await widget.controller.sendToDevice(widget.controller.pairedPeer!);
        return;
      }
      if (!RadarDiscoveryScreen.isOpen) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RadarDiscoveryScreen(controller: widget.controller),
          ),
        );
      }
      return;
    }

    if (payload.text != null && payload.text!.isNotEmpty && mounted) {
      await ClipboardBeamSheet.show(
        context,
        widget.controller,
        initialText: payload.text,
      );
    }
  }

  Widget _pageFor(int index) {
    switch (index) {
      case 1:
        return HistoryScreen(
          key: const ValueKey('history-tab'),
          controller: widget.controller,
          embedded: true,
        );
      case 2:
        return SettingsScreen(
          key: const ValueKey('settings-tab'),
          controller: widget.controller,
          embedded: true,
        );
      case 0:
      default:
        return HomeScreen(
          key: const ValueKey('home-tab'),
          controller: widget.controller,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: _pageFor(_index),
      ),
      bottomNavigationBar: AppBottomNav(
        index: _index,
        onChanged: (value) => setState(() => _index = value),
      ),
    );
  }
}
