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

/// Ensures that all local LAN HTTP / Web Share requests bypass any system proxy adapter
class DirectLanHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)..findProxy = (uri) => 'DIRECT';
  }

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) {
    return 'DIRECT';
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
    unawaited(AppLogger.clearOnExit());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      unawaited(AppLogger.clearOnExit());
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
