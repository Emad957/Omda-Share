import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'controllers/transfer_controller.dart';
import 'core/app_strings.dart';
import 'core/app_theme.dart';
import 'core/logger.dart';
import 'services/notification_service.dart';
import 'services/settings_service.dart';
import 'services/system_share_service.dart';
import 'ui/screens/main_shell.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// Ensures that local LAN HTTP / Web Share requests bypass any system proxy
/// adapter while delegating public hosts to the environment proxy configuration.
class DirectLanHttpOverrides extends HttpOverrides {
  static bool _isLocalOrPrivateHost(String host) {
    final h = host.trim().toLowerCase();
    if (h.isEmpty || h == 'localhost' || h.endsWith('.local')) {
      return true;
    }
    final addr = InternetAddress.tryParse(h);
    if (addr == null) return false;
    if (addr.isLoopback || addr.isLinkLocal) return true;
    if (addr.type == InternetAddressType.IPv4) {
      final b = addr.rawAddress;
      if (b[0] == 10 || b[0] == 127) return true;
      if (b[0] == 169 && b[1] == 254) return true;
      if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
      if (b[0] == 192 && b[1] == 168) return true;
      return false;
    }
    if (addr.type == InternetAddressType.IPv6) {
      final b = addr.rawAddress;
      if ((b[0] & 0xfe) == 0xfc) return true;
      final isV4Mapped = b.take(10).every((x) => x == 0) &&
          b[10] == 0xff &&
          b[11] == 0xff;
      if (isV4Mapped) {
        final v4 = InternetAddress.fromRawAddress(
          Uint8List.fromList(b.sublist(12, 16)),
          type: InternetAddressType.IPv4,
        );
        return _isLocalOrPrivateHost(v4.address);
      }
    }
    return false;
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..findProxy = (uri) => _isLocalOrPrivateHost(uri.host)
          ? 'DIRECT'
          : HttpClient.findProxyFromEnvironment(uri);
  }

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) {
    if (_isLocalOrPrivateHost(url.host)) {
      return 'DIRECT';
    }
    return super.findProxyFromEnvironment(url, environment);
  }
}

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // If OmdaShare is already running on Windows and launched via right-click
  // "Share with OmdaShare", hand off the paths to the open window and exit.
  if (await SystemShareService.tryForwardCliArgsToRunningInstance(args)) {
    exit(0);
  }

  // Force direct LAN traffic bypass of any VPN/system proxy
  HttpOverrides.global = DirectLanHttpOverrides();

  await AppLogger.init();
  await NotificationService.initialize();

  FlutterError.onError = (details) {
    AppLogger.error(
      'FlutterError: ${details.exceptionAsString()}',
      details.exception,
      details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    AppLogger.error('Uncaught async error: $error', error, stack);
    return true;
  };

  final settingsService = SettingsService();
  await settingsService.loadSettings();

  final transferController = TransferController(
    settingsService: settingsService,
  );
  await transferController.initialize();
  await SystemShareService.startWindowsSingleInstanceServer();
  await SystemShareService.ensureWindowsContextMenuDefault();

  final initialSharedPayload = await SystemShareService.consumeInitialPayload(
    args,
  );

  runApp(
    OmdaShareApp(
      settingsService: settingsService,
      transferController: transferController,
      initialSharedPayload: initialSharedPayload,
    ),
  );
}

class OmdaShareApp extends StatefulWidget {
  final SettingsService settingsService;
  final TransferController transferController;
  final SharedPayload? initialSharedPayload;

  const OmdaShareApp({
    super.key,
    required this.settingsService,
    required this.transferController,
    this.initialSharedPayload,
  });

  @override
  State<OmdaShareApp> createState() => _OmdaShareAppState();
}

class _OmdaShareAppState extends State<OmdaShareApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(SystemShareService.stopWindowsSingleInstanceServer());
    unawaited(AppLogger.close());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      unawaited(SystemShareService.stopWindowsSingleInstanceServer());
      unawaited(AppLogger.close());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.settingsService,
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: rootNavigatorKey,
          title: 'OmdaShare',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: widget.settingsService.themeMode,
          builder: (context, child) {
            final brightness = Theme.of(context).brightness;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppTheme.overlayStyleFor(brightness),
              child: child ?? const SizedBox.shrink(),
            );
          },
          locale: widget.settingsService.locale,
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: MainShell(
            controller: widget.transferController,
            initialSharedPayload: widget.initialSharedPayload,
          ),
        );
      },
    );
  }
}
