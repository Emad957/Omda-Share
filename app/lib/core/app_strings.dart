import 'package:flutter/material.dart';
import 'l10n_data.dart';

class LanguageOption {
  final String code;
  final String nativeName;
  final bool isRtl;
  final Locale locale;

  const LanguageOption({
    required this.code,
    required this.nativeName,
    required this.isRtl,
    required this.locale,
  });
}

class AppStrings {
  final Locale locale;
  const AppStrings(this.locale);

  static const List<LanguageOption> supportedLanguages = [
    LanguageOption(
      code: 'ar',
      nativeName: 'العربية',
      isRtl: true,
      locale: Locale('ar', 'EG'),
    ),
    LanguageOption(
      code: 'en',
      nativeName: 'English',
      isRtl: false,
      locale: Locale('en', 'US'),
    ),
    LanguageOption(
      code: 'fr',
      nativeName: 'Français',
      isRtl: false,
      locale: Locale('fr', 'FR'),
    ),
    LanguageOption(
      code: 'es',
      nativeName: 'Español',
      isRtl: false,
      locale: Locale('es', 'ES'),
    ),
    LanguageOption(
      code: 'de',
      nativeName: 'Deutsch',
      isRtl: false,
      locale: Locale('de', 'DE'),
    ),
    LanguageOption(
      code: 'ur',
      nativeName: 'اردو',
      isRtl: true,
      locale: Locale('ur', 'PK'),
    ),
  ];

  static List<Locale> get supportedLocales =>
      supportedLanguages.map((l) => l.locale).toList();

  static AppStrings of(BuildContext context) {
    final loc = Localizations.localeOf(context);
    return AppStrings(loc);
  }

  static AppStrings fromLocale(Locale? explicitLocale) {
    if (explicitLocale != null) return AppStrings(explicitLocale);
    return AppStrings(WidgetsBinding.instance.platformDispatcher.locale);
  }

  String get langCode {
    final code = locale.languageCode.toLowerCase();
    return supportedLanguages.any((l) => l.code == code) ? code : 'en';
  }

  bool get isArabic => langCode == 'ar';
  bool get isUrdu => langCode == 'ur';
  bool get isRtl => langCode == 'ar' || langCode == 'ur';

  String get currentLanguageName =>
      supportedLanguages.firstWhere((l) => l.code == langCode).nativeName;

  String tr(String key) {
    final entry = kOmdaShareL10n[key];
    if (entry == null) return key;
    return entry[langCode] ?? entry['en'] ?? key;
  }

  // ── Core Strings ─────────────────────────────────────────────────────────
  String get appName => tr('appName');
  String get tagLine => tr('tagLine');
  String get homeTab => tr('homeTab');
  String get send => tr('send');
  String get receive => tr('receive');
  String get webShare => tr('webShare');
  String get webShareTagline => tr('webShareTagline');
  String get history => tr('history');
  String get settings => tr('settings');
  String get myDevice => tr('myDevice');
  String get unnamedDevice => tr('unnamedDevice');
  String get deviceNameTitle => tr('deviceNameTitle');
  String get nearbyTitle => tr('nearbyTitle');
  String get searchingPeers => tr('searchingPeers');
  String get cannotFindIt => tr('cannotFindIt');
  String get phone => tr('phone');
  String get computer => tr('computer');
  String get firewallHidingPc => tr('firewallHidingPc');
  String get allow => tr('allow');
  String get firewallRulesApplied => tr('firewallRulesApplied');
  String get firewallManualHint => tr('firewallManualHint');
  String get transferringEllipsis => tr('transferringEllipsis');
  String get done => tr('done');
  String get ok => tr('ok');
  String get close => tr('close');
  String get cancel => tr('cancel');
  String get save => tr('save');
  String get delete => tr('delete');
  String get next => tr('next');
  String get openBtn => tr('openBtn');
  String get copy => tr('copy');
  String get copiedToClipboard => tr('copiedToClipboard');
  String get paste => tr('paste');
  String get unknown => tr('unknown');
  String get transferLabel => tr('transferLabel');
  String get browserLabel => tr('browserLabel');

  // ── Picker ───────────────────────────────────────────────────────────────
  String get selectFiles => tr('selectFiles');
  String get addFilesToTransfer => tr('addFilesToTransfer');
  String get sendFilesOrFolders => tr('sendFilesOrFolders');
  String get searchFilesHint => tr('searchFilesHint');
  String get clearAll => tr('clearAll');
  String get photos => tr('photos');
  String get videos => tr('videos');
  String get audio => tr('audio');
  String get documents => tr('documents');
  String get apps => tr('apps');
  String get folders => tr('folders');
  String get allFiles => tr('allFiles');
  String get recent => tr('recent');
  String get installed => tr('installed');
  String get apksTab => tr('apksTab');
  String get allVideos => tr('allVideos');
  String get browseFolders => tr('browseFolders');
  String get allTracks => tr('allTracks');
  String get noPhotosFound => tr('noPhotosFound');
  String get noVideosFound => tr('noVideosFound');
  String get noAudioFound => tr('noAudioFound');
  String get noDocumentsFound => tr('noDocumentsFound');
  String get noAppsFound => tr('noAppsFound');
  String get noApksFound => tr('noApksFound');
  String get newLabel => tr('newLabel');
  String get othersLabel => tr('othersLabel');
  String get internalStorage => tr('internalStorage');
  String get pcFolders => tr('pcFolders');
  String get pickFiles => tr('pickFiles');
  String get pickFolder => tr('pickFolder');
  String get customFolder => tr('customFolder');
  String get folderEmpty => tr('folderEmpty');
  String get folderTapToOpen => tr('folderTapToOpen');
  String get selectFolder => tr('selectFolder');
  String get noFilesSelected => tr('noFilesSelected');
  String get dropHereActive => tr('dropHereActive');
  String get dragDropPrompt => tr('dragDropPrompt');
  String get dragDropSubtitle => tr('dragDropSubtitle');

  // ── Discovery / QR / Preparations ────────────────────────────────────────
  String get findDevice => tr('findDevice');
  String get readyToReceiveWifi => tr('readyToReceiveWifi');
  String get tapToConnect => tr('tapToConnect');
  String get nearbyDevices => tr('nearbyDevices');
  String get noDevicesYet => tr('noDevicesYet');
  String get howToConnect => tr('howToConnect');
  String get hotspot => tr('hotspot');
  String get scanQrCode => tr('scanQrCode');
  String get myQr => tr('myQr');
  String get connectByIp => tr('connectByIp');
  String get qrCodeTitle => tr('qrCodeTitle');
  String get networkLabel => tr('networkLabel');
  String get passwordLabel => tr('passwordLabel');
  String get openNetwork => tr('openNetwork');
  String get preparationsTitle => tr('preparationsTitle');
  String get preparationsComplete => tr('preparationsComplete');
  String get enableRequiredOptions => tr('enableRequiredOptions');
  String get turnOnWifi => tr('turnOnWifi');
  String get turnOnWifiDesc => tr('turnOnWifiDesc');
  String get openGps => tr('openGps');
  String get openGpsDesc => tr('openGpsDesc');
  String get nearbyPerm => tr('nearbyPerm');
  String get nearbyPermDesc => tr('nearbyPermDesc');
  String get cameraPerm => tr('cameraPerm');
  String get cameraPermDesc => tr('cameraPermDesc');
  String get storagePerm => tr('storagePerm');
  String get storagePermDesc => tr('storagePermDesc');
  String get receiveFiles => tr('receiveFiles');
  String get starting5GhzDirect => tr('starting5GhzDirect');
  String get configuringReceiverGroup => tr('configuringReceiverGroup');
  String get band5GhzActive => tr('band5GhzActive');
  String get wifiDirectActive => tr('wifiDirectActive');
  String get localNetworkLan => tr('localNetworkLan');
  String get scanQrWithSender => tr('scanQrWithSender');
  String get scanQrSub => tr('scanQrSub');
  String get connectingToReceiver => tr('connectingToReceiver');
  String get couldNotConnectPeer => tr('couldNotConnectPeer');
  String get decodingQrImage => tr('decodingQrImage');
  String get couldNotDecodeImage => tr('couldNotDecodeImage');
  String get invalidOmdaQr => tr('invalidOmdaQr');
  String get noQrFoundInImage => tr('noQrFoundInImage');
  String get pointCameraAtQr => tr('pointCameraAtQr');
  String get acceptSystemPromptHint => tr('acceptSystemPromptHint');
  String get selectReceiver => tr('selectReceiver');
  String get nearbySameWifi => tr('nearbySameWifi');
  String get searchingMobileHint => tr('searchingMobileHint');
  String get orConnectQrMobile => tr('orConnectQrMobile');
  String get uploadQrImage => tr('uploadQrImage');
  String get uploadQrImageSub => tr('uploadQrImageSub');
  String get chooseImage => tr('chooseImage');
  String get mobileWifi => tr('mobileWifi');
  String get manualIp => tr('manualIp');
  String get pasteQr => tr('pasteQr');
  String get networkSsidUnderQr => tr('networkSsidUnderQr');
  String get connectAndSend => tr('connectAndSend');
  String get mobileIpAddress => tr('mobileIpAddress');
  String get pasteQrJson => tr('pasteQrJson');
  String get invalidQrJson => tr('invalidQrJson');

  // ── Transfer ─────────────────────────────────────────────────────────────
  String get startingEllipsis => tr('startingEllipsis');
  String get completed => tr('transferCompleted');
  String get failed => tr('transferFailed');
  String get cancelled => tr('cancelled');
  String get failedLabel => tr('failedLabel');
  String get connectionLost => tr('connectionLost');
  String get transferCancelled => tr('transferCancelled');
  String get paused => tr('paused');
  String get pause => tr('pause');
  String get resume => tr('resume');
  String get addFiles => tr('addFiles');
  String get retry => tr('retry');
  String get sendMore => tr('sendMore');
  String get sendFiles => tr('sendFiles');
  String get cancelTransferConfirm => tr('cancelTransferTitle');
  String get cancelTransferBody => tr('cancelTransferBody');
  String get cancelDisconnectBody => tr('cancelDisconnectBody');
  String get keepTransferring => tr('keepTransferring');
  String get yesCancel => tr('yesCancel');
  String get checking => tr('checking');
  String get waiting => tr('waiting');
  String get wired => tr('wired');
  String get stageIdle => tr('stageIdle');
  String get stageConnecting => tr('stageConnecting');
  String get stageHandshake => tr('stageHandshake');
  String get stageKeyExchange => tr('stageKeyExchange');
  String get stageWaitingApproval => tr('stageWaitingApproval');
  String get stageManifest => tr('stageManifest');
  String get stageDataChannels => tr('stageDataChannels');
  String get stageFirstChunk => tr('stageFirstChunk');
  String get stageStreaming => tr('stageStreaming');
  String get stageVerifying => tr('stageVerifying');

  // ── Inbound Approval & History ───────────────────────────────────────────
  String get alwaysAcceptFromDevice => tr('alwaysAcceptFromDevice');
  String get accept => tr('accept');
  String get reject => tr('reject');
  String get insufficientDiskSpace => tr('insufficientDiskSpace');
  String get noHistory => tr('noHistory');
  String get clearHistory => tr('clearHistory');
  String get clearHistoryBody => tr('clearHistoryBody');
  String get today => tr('today');
  String get yesterday => tr('yesterday');
  String get thisWeek => tr('thisWeek');
  String get thisMonth => tr('thisMonth');
  String get sendAgain => tr('sendAgain');
  String get dirTo => tr('dirTo');
  String get dirFrom => tr('dirFrom');
  String get amLabel => tr('amLabel');
  String get pmLabel => tr('pmLabel');

  // ── Settings & Diagnostics ───────────────────────────────────────────────
  String get storageLocation => tr('storageLocation');
  String get language => tr('language');
  String get theme => tr('theme');
  String get darkTheme => tr('darkTheme');
  String get lightTheme => tr('lightTheme');
  String get systemTheme => tr('systemTheme');
  String get trustedDevices => tr('trustedDevices');
  String get noTrustedDevices => tr('noTrustedDevices');
  String get hotspotIp => tr('hotspotIp');
  String get testConnection => tr('testConnection');
  String get networkBenchmark => tr('networkBenchmark');
  String get logsTitle => tr('logsTitle');
  String get copyLogs => tr('copyLogs');
  String get logsCopied => tr('logsCopied');
  String get windowsSendToMenu => tr('windowsSendToMenu');
  String get enabled => tr('enabled');
  String get off => tr('off');
  String get aboutPrivacy => tr('aboutPrivacy');
  String get aboutBody => tr('aboutBody');
  String get welcomeGuide => tr('welcomeGuide');
  String get checkConnectionTitle => tr('checkConnectionTitle');
  String get otherDeviceIpHint => tr('otherDeviceIpHint');
  String get checkBtn => tr('checkBtn');
  String get benchmarkSubtitle => tr('benchmarkSubtitle');
  String get startBtn => tr('startBtn');
  String get directConnect => tr('directConnect');
  String get connectBtn => tr('connectBtn');
  String get foundInSettingsHint => tr('foundInSettingsHint');

  // ── Web Share ────────────────────────────────────────────────────────────
  String get webShareActive => tr('webShareActive');
  String get stopWebShare => tr('stopWebShare');
  String get startWebShare => tr('startWebShare');
  String get urlCopied => tr('urlCopied');
  String get protectWithPin => tr('protectWithPin');
  String get confirmBrowserUploads => tr('confirmBrowserUploads');
  String get browserUploadRequest => tr('browserUploadRequest');
  String get proxyNotice => tr('proxyNotice');
  String get slow24GhzTip => tr('slow24GhzTip');
  String get webSendingLabel => tr('webSendingLabel');
  String get webReceivingLabel => tr('webReceivingLabel');

  // ── Dialogs / Clipboard / 5GHz / Onboarding ──────────────────────────────
  String get connectDevicesTitle => tr('connectDevicesTitle');
  String get sameWifiTitle => tr('sameWifiTitle');
  String get sameWifiBody => tr('sameWifiBody');
  String get phoneHotspotTitle => tr('phoneHotspotTitle');
  String get phoneHotspotBody => tr('phoneHotspotBody');
  String get stillNotFoundTitle => tr('stillNotFoundTitle');
  String get stillNotFoundBody => tr('stillNotFoundBody');
  String get startHotspotHere => tr('startHotspotHere');
  String get hotspotDisconnectsWifi => tr('hotspotDisconnectsWifi');
  String get couldNotStartHotspot => tr('couldNotStartHotspot');
  String get couldNotStartHotspotBody => tr('couldNotStartHotspotBody');
  String get hotspotIsOn => tr('hotspotIsOn');
  String get hotspotJoinGuide => tr('hotspotJoinGuide');
  String get clipboardShare => tr('clipboardShare');
  String get clipboardTagline => tr('clipboardTagline');
  String get enterOrPasteText => tr('enterOrPasteText');
  String get clipboardInputHint => tr('clipboardInputHint');
  String get sendToNearbyDevice => tr('sendToNearbyDevice');
  String get enableMaxSpeed5Ghz => tr('enableMaxSpeed5Ghz');
  String get currentWifiSlow => tr('currentWifiSlow');
  String get continueNormally => tr('continueNormally');
  String get enable5Ghz => tr('enable5Ghz');
  String get enabling5GhzChannel => tr('enabling5GhzChannel');
  String get fallbackCurrentWifi => tr('fallbackCurrentWifi');
  String get onboardTitle1 => tr('onboardTitle1');
  String get onboardBody1 => tr('onboardBody1');
  String get onboardTitle2 => tr('onboardTitle2');
  String get onboardBody2 => tr('onboardBody2');
  String get onboardTitle3 => tr('onboardTitle3');
  String get onboardBody3 => tr('onboardBody3');
  String get skip => tr('skip');
  String get getStarted => tr('getStarted');
  String get openFolder => tr('openFolder');
  String get folder => tr('folder');
  String get permissionInstallUnknownApps => tr('permissionInstallUnknownApps');
  String get apkManualInstallTitle => tr('apkManualInstallTitle');
  String apkManualInstallBody(String name) =>
      tr('apkManualInstallBody').replaceAll('{name}', name);
  String get fileNotFound => tr('fileNotFound');
  String get wantFasterTransfers => tr('wantFasterTransfers');
  String get ultraFastMode => tr('ultraFastMode');
  String get ultraFastSub => tr('ultraFastSub');
  String get directUnavailableUsingHotspot => tr('directUnavailableUsingHotspot');
  String get couldNotStartDirectOrHotspot => tr('couldNotStartDirectOrHotspot');
  String get joinedNoAnswer => tr('joinedNoAnswer');
  String get joinNetworkSteps => tr('joinNetworkSteps');
  String get wifiSettingsBtn => tr('wifiSettingsBtn');
  String get requestSentPickFiles => tr('requestSentPickFiles');
  String get notReachableCheckNetwork => tr('notReachableCheckNetwork');
  String get couldNotReachDirectConnect => tr('couldNotReachDirectConnect');
  String get connectTestByIpTitle => tr('connectTestByIpTitle');
  String get targetIpAddress => tr('targetIpAddress');
  String get portDefault53318 => tr('portDefault53318');
  String get testPortsBtn => tr('testPortsBtn');
  String get connectAndTransferBtn => tr('connectAndTransferBtn');
  String get portTcp53318 => tr('portTcp53318');
  String get portWeb53319 => tr('portWeb53319');
  String get portTroubleshooting => tr('portTroubleshooting');
  String get missingSsidQr => tr('missingSsidQr');
  String get noIpInQr => tr('noIpInQr');
  String get unrecognizedQr => tr('unrecognizedQr');
  String get enterValidIp => tr('enterValidIp');
  String get scanSenderQr => tr('scanSenderQr');
  String get scanWithPhoneToReceive => tr('scanWithPhoneToReceive');
  String get showPcQr => tr('showPcQr');
  String get connectManually => tr('connectManually');
  String get pairingCodeLabel => tr('pairingCodeLabel');
  String get connectedReadyBothWays => tr('connectedReadyBothWays');
  String get disconnectSession => tr('disconnectSession');
  String get peerDisconnected => tr('peerDisconnected');
  String get peerDeclinedPairing => tr('peerDeclinedPairing');
  String get direct5GhzBadge => tr('direct5GhzBadge');
  String get pairedRoomTitle => tr('pairedRoomTitle');
  String get sendText => tr('sendText');
  String get connectViaQr => tr('connectViaQr');
  String get desktopHotspotConnect => tr('desktopHotspotConnect');
  String get desktopHotspotConnectSub => tr('desktopHotspotConnectSub');
  String get showPcQrSub => tr('showPcQrSub');
  String get windowsRightClickMenu => tr('windowsRightClickMenu');
  String get contacts => tr('contacts');
  String get noContactsFound => tr('noContactsFound');
  String get contactsPermissionNeeded => tr('contactsPermissionNeeded');
  String get grantAccess => tr('grantAccess');
  String get byDate => tr('byDate');
  String get allContacts => tr('allContacts');
  String get selectAll => tr('selectAll');
  String get deselectAll => tr('deselectAll');
  String get sameWifiOrHotspot => tr('sameWifiOrHotspot');
  String get sentDirectionLabel => tr('sentDirectionLabel');
  String get receivedDirectionLabel => tr('receivedDirectionLabel');
  String get exchangedDirectionLabel => tr('exchangedDirectionLabel');
  String get transferredFilesTitle => tr('transferredFilesTitle');
  String get openFile => tr('openFile');
  String get deleteEntry => tr('deleteEntry');
  String get webReceivedFiles => tr('webReceivedFiles');
  String get savedToFolder => tr('savedToFolder');
  String get noWebUploadsYet => tr('noWebUploadsYet');

  // ── Parameterized Helpers ────────────────────────────────────────────────

  String filesCountLabel(int count) {
    switch (langCode) {
      case 'ar':
        return count == 1 ? 'ملف واحد' : '$count ملفات';
      case 'fr':
        return count == 1 ? '1 fichier' : '$count fichiers';
      case 'es':
        return count == 1 ? '1 archivo' : '$count archivos';
      case 'de':
        return count == 1 ? '1 Datei' : '$count Dateien';
      case 'ur':
        return count == 1 ? '1 فائل' : '$count فائلیں';
      default:
        return count == 1 ? '1 file' : '$count files';
    }
  }

  String transfersCountLabel(int count) {
    switch (langCode) {
      case 'ar':
        return count == 1 ? 'عملية نقل واحدة' : '$count عمليات نقل';
      case 'fr':
        return count == 1 ? '1 transfert' : '$count transferts';
      case 'es':
        return count == 1 ? '1 transferencia' : '$count transferencias';
      case 'de':
        return count == 1 ? '1 Übertragung' : '$count Übertragungen';
      case 'ur':
        return count == 1 ? '1 ٹرانسفر' : '$count ٹرانسفرز';
      default:
        return count == 1 ? '1 transfer' : '$count transfers';
    }
  }

  String filesSelectedLabel(int count) {
    switch (langCode) {
      case 'ar':
        return count == 0 ? noFilesSelected : '$count ملفات مختارة';
      case 'fr':
        return '$count fichier(s) sélectionné(s)';
      case 'es':
        return '$count archivo(s) seleccionado(s)';
      case 'de':
        return '$count Datei(en) ausgewählt';
      case 'ur':
        return '$count فائلیں منتخب';
      default:
        return '$count file(s) selected';
    }
  }

  String itemsCountLabel(int count) {
    switch (langCode) {
      case 'ar':
        return '$count عنصر';
      case 'fr':
        return '$count élément(s)';
      case 'es':
        return '$count elemento(s)';
      case 'de':
        return '$count Element(e)';
      case 'ur':
        return '$count آئٹمز';
      default:
        return '$count items';
    }
  }

  String addingFolder(String name) {
    switch (langCode) {
      case 'ar':
        return 'جارٍ إضافة مجلد $name بالكامل...';
      case 'fr':
        return 'Ajout du dossier $name...';
      case 'es':
        return 'Añadiendo carpeta $name...';
      case 'de':
        return 'Ordner $name wird hinzugefügt...';
      case 'ur':
        return 'فولڈر $name شامل کیا جا رہا ہے...';
      default:
        return 'Adding folder $name...';
    }
  }

  String queuedNotice(int count) {
    switch (langCode) {
      case 'ar':
        return 'تمت إضافة $count ملفات، سيتم الإرسال فور انتهاء النقل الحالي';
      case 'fr':
        return '$count fichier(s) en file d’attente — envoi après le transfert en cours';
      case 'es':
        return '$count archivo(s) en cola — se enviarán al terminar el actual';
      case 'de':
        return '$count Datei(en) in Warteschlange — werden nach Abschluss gesendet';
      case 'ur':
        return '$count فائلیں قطار میں شامل ہیں — موجودہ منتقلی کے بعد بھیجی جائیں گی';
      default:
        return '$count file(s) queued — will send when current transfer finishes';
    }
  }

  String queueWaitingBanner(int count) {
    switch (langCode) {
      case 'ar':
        return 'قائمة الانتظار: $count ملفات ستُرسل فور الانتهاء';
      case 'fr':
        return 'File d’attente : $count fichier(s) en attente';
      case 'es':
        return 'En cola: $count archivo(s) esperando';
      case 'de':
        return 'Warteschlange: $count Datei(en) warten';
      case 'ur':
        return 'قطار میں: $count فائلیں منتقلی کی منتظر ہیں';
      default:
        return 'Queue: $count file(s) waiting to send';
    }
  }

  String sendingToPeer(String peerName) {
    switch (langCode) {
      case 'ar':
        return 'جارٍ الإرسال إلى $peerName';
      case 'fr':
        return 'Envoi vers $peerName';
      case 'es':
        return 'Enviando a $peerName';
      case 'de':
        return 'Senden an $peerName';
      case 'ur':
        return '$peerName کو بھیجا جا رہا ہے';
      default:
        return 'Sending to $peerName';
    }
  }

  String receivingFromPeer(String peerName) {
    switch (langCode) {
      case 'ar':
        return 'جارٍ الاستلام من $peerName';
      case 'fr':
        return 'Réception depuis $peerName';
      case 'es':
        return 'Recibiendo de $peerName';
      case 'de':
        return 'Empfangen von $peerName';
      case 'ur':
        return '$peerName سے وصول کیا جا رہا ہے';
      default:
        return 'Receiving from $peerName';
    }
  }

  String peerCancelledTransfer(String peerName) {
    switch (langCode) {
      case 'ar':
        return 'ألغى $peerName عملية النقل';
      case 'fr':
        return '$peerName a annulé le transfert';
      case 'es':
        return '$peerName canceló la transferencia';
      case 'de':
        return '$peerName hat die Übertragung abgebrochen';
      case 'ur':
        return '$peerName نے منتقلی منسوخ کر دی';
      default:
        return '$peerName cancelled the transfer';
    }
  }

  String waitingPeerConfirm(String peerName) {
    switch (langCode) {
      case 'ar':
        return 'في انتظار موافقة $peerName...';
      case 'fr':
        return 'En attente de confirmation de $peerName...';
      case 'es':
        return 'Esperando confirmación de $peerName...';
      case 'de':
        return 'Warten auf Bestätigung von $peerName...';
      case 'ur':
        return '$peerName کی تصدیق کا انتظار ہے...';
      default:
        return 'Waiting for $peerName to confirm...';
    }
  }

  String peerWantsToConnect(String peerName) {
    switch (langCode) {
      case 'ar':
        return '$peerName يريد الاتصال بك';
      case 'fr':
        return '$peerName souhaite se connecter';
      case 'es':
        return '$peerName quiere conectarse contigo';
      case 'de':
        return '$peerName möchte sich verbinden';
      case 'ur':
        return '$peerName آپ سے جڑنا چاہتا ہے';
      default:
        return '$peerName wants to connect with you';
    }
  }

  String timeLeftLabel(String formattedDuration) {
    switch (langCode) {
      case 'ar':
        return 'متبقي $formattedDuration';
      case 'fr':
        return '$formattedDuration restant';
      case 'es':
        return 'queda $formattedDuration';
      case 'de':
        return 'noch $formattedDuration';
      case 'ur':
        return '$formattedDuration باقی';
      default:
        return '$formattedDuration left';
    }
  }

  String folderSummary(int count, String size) {
    return '$folder · ${filesCountLabel(count)} · $size';
  }

  String inboundWantsToSend(String name, int count) {
    switch (langCode) {
      case 'ar':
        return 'يريد $name إرسال ${filesCountLabel(count)}';
      case 'fr':
        return '$name souhaite envoyer ${filesCountLabel(count)}';
      case 'es':
        return '$name quiere enviar ${filesCountLabel(count)}';
      case 'de':
        return '$name möchte ${filesCountLabel(count)} senden';
      case 'ur':
        return '$name آپ کو ${filesCountLabel(count)} بھیجنا چاہتا ہے';
      default:
        return '$name wants to send ${filesCountLabel(count)}';
    }
  }

  String freeSpaceLabel(String size) {
    switch (langCode) {
      case 'ar':
        return 'متاح $size';
      case 'fr':
        return '$size libres';
      case 'es':
        return '$size libres';
      case 'de':
        return '$size frei';
      case 'ur':
        return '$size خالی';
      default:
        return '$size free';
    }
  }

  String checkPeerTitle(String peerName) {
    switch (langCode) {
      case 'ar':
        return 'فحص الاتصال: $peerName';
      case 'fr':
        return 'Test : $peerName';
      case 'es':
        return 'Comprobar: $peerName';
      case 'de':
        return 'Prüfung: $peerName';
      case 'ur':
        return 'کنیکشن چیک: $peerName';
      default:
        return 'Check: $peerName';
    }
  }

  String testingPeerConnection(String peerName) {
    switch (langCode) {
      case 'ar':
        return 'جارٍ اختبار الاتصال والاقتران مع $peerName...';
      case 'fr':
        return 'Test de connexion avec $peerName...';
      case 'es':
        return 'Probando conexión con $peerName...';
      case 'de':
        return 'Verbindung mit $peerName wird getestet...';
      case 'ur':
        return '$peerName کے ساتھ کنیکشن چیک کیا جا رہا ہے...';
      default:
        return 'Testing connection & pairing with $peerName...';
    }
  }

  String probingPortsFor(String ip) {
    switch (langCode) {
      case 'ar':
        return 'جارٍ فحص المنفذين 53318 و 53319 على $ip...';
      case 'fr':
        return 'Test des ports 53318 & 53319 sur $ip...';
      case 'es':
        return 'Probando puertos 53318 y 53319 en $ip...';
      case 'de':
        return 'Prüfe Ports 53318 & 53319 auf $ip...';
      case 'ur':
        return '$ip پر پورٹس 53318 اور 53319 چیک ہو رہے ہیں...';
      default:
        return 'Probing ports 53318 & 53319 on $ip...';
    }
  }

  String portTestForIp(String ip) {
    switch (langCode) {
      case 'ar':
        return 'فحص منافذ $ip';
      case 'fr':
        return 'Test des ports de $ip';
      case 'es':
        return 'Prueba de puertos para $ip';
      case 'de':
        return 'Port-Test für $ip';
      case 'ur':
        return '$ip کے پورٹس کا ٹیسٹ';
      default:
        return 'Port Test for $ip';
    }
  }

  String currentPinLabel(String pin) {
    switch (langCode) {
      case 'ar':
        return 'الرمز الحالي: $pin';
      case 'fr':
        return 'PIN actuel : $pin';
      case 'es':
        return 'PIN actual: $pin';
      case 'de':
        return 'Aktuelle PIN: $pin';
      case 'ur':
        return 'موجودہ PIN: $pin';
      default:
        return 'Current PIN: $pin';
    }
  }

  String browserUploadQuestion(String clientIp, String fileName, String size) {
    final sizeSuffix = size.isNotEmpty ? ' ($size)' : '';
    switch (langCode) {
      case 'ar':
        return 'يريد الجهاز ($clientIp) إرسال "$fileName"$sizeSuffix. هل توافق؟';
      case 'fr':
        return 'L’appareil ($clientIp) veut envoyer « $fileName »$sizeSuffix. Accepter ?';
      case 'es':
        return 'El dispositivo ($clientIp) quiere subir "$fileName"$sizeSuffix. ¿Aceptar?';
      case 'de':
        return 'Gerät ($clientIp) möchte "$fileName"$sizeSuffix senden. Annehmen?';
      case 'ur':
        return 'ڈیوائس ($clientIp) "$fileName"$sizeSuffix بھیجنا چاہتی ہے۔ کیا آپ قبول کرتے ہیں؟';
      default:
        return 'Device ($clientIp) wants to upload "$fileName"$sizeSuffix. Accept?';
    }
  }

  String browserFileReceived(String fileName, String size) {
    switch (langCode) {
      case 'ar':
        return 'وصل ملف من المتصفح: $fileName ($size)';
      case 'fr':
        return 'Fichier reçu du navigateur : $fileName ($size)';
      case 'es':
        return 'Archivo recibido del navegador: $fileName ($size)';
      case 'de':
        return 'Datei vom Browser empfangen: $fileName ($size)';
      case 'ur':
        return 'براؤزر سے فائل موصول ہوئی: $fileName ($size)';
      default:
        return 'File received from browser: $fileName ($size)';
    }
  }

  String failedStartWebServer(Object err) {
    switch (langCode) {
      case 'ar':
        return 'تعذّر تشغيل خادم المشاركة: $err';
      case 'fr':
        return 'Impossible de démarrer le serveur : $err';
      case 'es':
        return 'Error al iniciar el servidor web: $err';
      case 'de':
        return 'Web-Server konnte nicht gestartet werden: $err';
      case 'ur':
        return 'ویب سرور شروع نہیں ہو سکا: $err';
      default:
        return 'Failed to start web server: $err';
    }
  }

  String sentTextTo(String peerName) {
    switch (langCode) {
      case 'ar':
        return 'تم إرسال النص إلى $peerName';
      case 'fr':
        return 'Texte envoyé à $peerName';
      case 'es':
        return 'Texto enviado a $peerName';
      case 'de':
        return 'Text an $peerName gesendet';
      case 'ur':
        return '$peerName کو ٹیکسٹ بھیج دیا گیا';
      default:
        return 'Sent text to $peerName';
    }
  }

  String failedTextTo(String peerName) {
    switch (langCode) {
      case 'ar':
        return 'تعذّر إرسال النص إلى $peerName';
      case 'fr':
        return 'Échec de l’envoi à $peerName';
      case 'es':
        return 'No se pudo enviar texto a $peerName';
      case 'de':
        return 'Text an $peerName fehlgeschlagen';
      case 'ur':
        return '$peerName کو ٹیکسٹ نہیں بھیجا جا سکا';
      default:
        return 'Could not send text to $peerName';
    }
  }

  String textFromPeer(String senderName) {
    switch (langCode) {
      case 'ar':
        return 'نص مستلم من $senderName';
      case 'fr':
        return 'Texte reçu de $senderName';
      case 'es':
        return 'Texto recibido de $senderName';
      case 'de':
        return 'Text von $senderName';
      case 'ur':
        return '$senderName سے موصول ٹیکسٹ';
      default:
        return 'Text from $senderName';
    }
  }

  String peerAskedForFiles(String peerName) {
    switch (langCode) {
      case 'ar':
        return 'طلب $peerName ملفات منك';
      case 'fr':
        return '$peerName demande des fichiers';
      case 'es':
        return '$peerName solicitó archivos';
      case 'de':
        return '$peerName fragt nach Dateien';
      case 'ur':
        return '$peerName نے آپ سے فائلیں مانگی ہیں';
      default:
        return '$peerName asked for files';
    }
  }

  String get pickFilesPrompt {
    switch (langCode) {
      case 'ar':
        return 'اختر الملفات التي تريد إرسالها.';
      case 'fr':
        return 'Choisissez les fichiers à envoyer.';
      case 'es':
        return 'Elige los archivos que quieres enviar.';
      case 'de':
        return 'Wählen Sie die zu sendenden Dateien aus.';
      case 'ur':
        return 'وہ فائلیں منتخب کریں جو آپ بھیجنا چاہتے ہیں۔';
      default:
        return 'Pick the files you want to send.';
    }
  }

  String get ignore => switch (langCode) {
        'ar' => 'تجاهل',
        'fr' => 'Ignorer',
        'es' => 'Ignorar',
        'de' => 'Ignorieren',
        'ur' => 'نظر انداز کریں',
        _ => 'Ignore',
      };

  String thisDeviceIp(String ip) {
    switch (langCode) {
      case 'ar':
        return 'عنوان جهازك: $ip';
      case 'fr':
        return 'Cet appareil : $ip';
      case 'es':
        return 'Este dispositivo: $ip';
      case 'de':
        return 'Dieses Gerät: $ip';
      case 'ur':
        return 'اس ڈیوائس کا IP: $ip';
      default:
        return 'This device: $ip';
    }
  }

  String connectingToIp(String ip) {
    switch (langCode) {
      case 'ar':
        return 'جارٍ الاتصال بـ $ip...';
      case 'fr':
        return 'Connexion à $ip...';
      case 'es':
        return 'Conectando a $ip...';
      case 'de':
        return 'Verbinde mit $ip...';
      case 'ur':
        return '$ip سے رابطہ ہو رہا ہے...';
      default:
        return 'Connecting to $ip...';
    }
  }

  String windowsSendToToast(bool removed, bool ok) {
    if (!ok) {
      return switch (langCode) {
        'ar' => 'تعذّر تحديث اختصار ويندوز',
        'fr' => 'Impossible de modifier le raccourci Windows',
        'es' => 'No se pudo actualizar el acceso directo',
        'de' => 'Windows-Verknüpfung konnte nicht geändert werden',
        'ur' => 'ونڈوز شارٹ کٹ اپ ڈیٹ نہیں ہو سکا',
        _ => 'Could not update Windows shortcut',
      };
    }
    if (removed) {
      return switch (langCode) {
        'ar' => 'تمت الإزالة من قائمة "إرسال إلى"',
        'fr' => 'Supprimé du menu Envoyer vers',
        'es' => 'Eliminado del menú Enviar a',
        'de' => 'Aus „Senden an“ entfernt',
        'ur' => 'ونڈوز Send to مینو سے ہٹا دیا گیا',
        _ => 'Removed from Windows Send to menu',
      };
    }
    return switch (langCode) {
      'ar' => 'تمت الإضافة لقائمة كليك يمين ← إرسال إلى',
      'fr' => 'Ajouté au clic droit → Envoyer vers',
      'es' => 'Añadido al clic derecho → Enviar a',
      'de' => 'Zu Rechtsklick → Senden an hinzugefügt',
      'ur' => 'ونڈوز رائٹ کلک ← Send to میں شامل ہو گیا',
      _ => 'Added to Windows Right-click → Send to',
    };
  }

  String windowsRightClickToast(bool removed, bool ok) {
    if (!ok) {
      return switch (langCode) {
        'ar' => 'تعذّر تحديث قائمة كليك يمين في ويندوز',
        'fr' => 'Impossible de modifier le menu clic droit',
        'es' => 'No se pudo actualizar el menú contextual',
        'de' => 'Kontextmenü konnte nicht aktualisiert werden',
        'ur' => 'ونڈوز رائٹ کلک مینو اپ ڈیٹ نہیں ہو سکا',
        _ => 'Could not update Windows right-click menu',
      };
    }
    if (removed) {
      return switch (langCode) {
        'ar' => 'تمت الإزالة من قائمة كليك يمين',
        'fr' => 'Supprimé du menu clic droit',
        'es' => 'Eliminado del menú contextual',
        'de' => 'Aus dem Kontextmenü entfernt',
        'ur' => 'ونڈوز رائٹ کلک مینو سے ہٹا دیا گیا',
        _ => 'Removed from Windows right-click menu',
      };
    }
    return switch (langCode) {
      'ar' => 'تمت إضافة "Share with OmdaShare" لقائمة كليك يمين',
      'fr' => 'Ajouté au menu clic droit',
      'es' => 'Añadido al menú contextual',
      'de' => 'Zum Kontextmenü hinzugefügt',
      'ur' => 'ونڈوز رائٹ کلک مینو میں شامل کر دیا گیا',
      _ => 'Added "Share with OmdaShare" to right-click menu',
    };
  }

  String connectingTo5Ghz(String name) => switch (langCode) {
        'ar' => 'جاري الاتصال بـ $name (5GHz)...',
        'fr' => 'Connexion à $name (5 GHz)...',
        'es' => 'Conectando a $name (5 GHz)...',
        'de' => 'Verbinde mit $name (5 GHz)...',
        'ur' => '$name (5GHz) سے رابطہ ہو رہا ہے...',
        _ => 'Connecting to $name (5GHz)...',
      };

  String couldNotJoinNetwork(String name) => switch (langCode) {
        'ar' => 'تعذّر الانضمام لشبكة $name — تأكد من الموافقة على رسالة النظام',
        'fr' => 'Impossible de rejoindre $name — acceptez la demande système',
        'es' => 'No se pudo unir a $name — acepta el aviso del sistema',
        'de' => 'Beitritt zu $name fehlgeschlagen — Systemabfrage bestätigen',
        'ur' => '$name نیٹ ورک سے جڑ نہیں سکے — سسٹم پرامپٹ قبول کریں',
        _ => 'Could not join $name — please accept system prompt',
      };

  String connectedStartingTransfer(String name) => switch (langCode) {
        'ar' => 'تم الاتصال بـ $name — جاري بدء النقل...',
        'fr' => 'Connecté à $name — démarrage du transfert...',
        'es' => 'Conectado a $name — iniciando transferencia...',
        'de' => 'Verbunden mit $name — Übertragung startet...',
        'ur' => '$name سے رابطہ ہوگیا — منتقلی شروع ہو رہی ہے...',
        _ => 'Connected to $name — starting transfer...',
      };

  String joinNetworkTitle(String name) => switch (langCode) {
        'ar' => 'اتصل بشبكة $name',
        'fr' => 'Rejoindre le réseau de $name',
        'es' => 'Unirse a la red de $name',
        'de' => 'Mit $name verbinden',
        'ur' => '$name کے نیٹ ورک سے جڑیں',
        _ => "Join $name's network",
      };

  String reachableMs(int ms) => switch (langCode) {
        'ar' => 'متاح ($ms ms)',
        'fr' => 'JOIGNABLE ($ms ms)',
        'es' => 'ACCESIBLE ($ms ms)',
        'de' => 'ERREICHBAR ($ms ms)',
        'ur' => 'دستیاب ($ms ms)',
        _ => 'REACHABLE ($ms ms)',
      };

  String blockedErr(String err) => switch (langCode) {
        'ar' => 'محجوب: $err',
        'fr' => 'BLOQUÉ : $err',
        'es' => 'BLOQUEADO: $err',
        'de' => 'BLOCKIERT: $err',
        'ur' => 'بلاک: $err',
        _ => 'BLOCKED: $err',
      };

  String connectingMobileNet(String ssid) => switch (langCode) {
        'ar' => 'جارٍ الاتصال بشبكة الموبايل ($ssid)...',
        'fr' => 'Connexion au réseau mobile ($ssid)...',
        'es' => 'Conectando a la red móvil ($ssid)...',
        'de' => 'Verbinde mit Mobilnetz ($ssid)...',
        'ur' => 'موبائل نیٹ ورک ($ssid) سے رابطہ ہو رہا ہے...',
        _ => 'Connecting to mobile network ($ssid)...',
      };

  String couldNotConnectSsid(String ssid) => switch (langCode) {
        'ar' => 'تعذّر الاتصال بشبكة $ssid',
        'fr' => 'Impossible de se connecter à $ssid',
        'es' => 'No se pudo conectar a $ssid',
        'de' => 'Verbindung zu $ssid fehlgeschlagen',
        'ur' => '$ssid سے رابطہ نہیں ہو سکا',
        _ => 'Could not connect to $ssid',
      };

  String connectingDirectTo(String name) => switch (langCode) {
        'ar' => 'جاري الاتصال المباشر بشبكة $name...',
        'fr' => 'Connexion directe à $name...',
        'es' => 'Conectando directamente a $name...',
        'de' => 'Direktverbindung zu $name...',
        'ur' => '$name سے براہِ راست رابطہ ہو رہا ہے...',
        _ => 'Connecting directly to $name...',
      };

  String connectingLanTo(String name) => switch (langCode) {
        'ar' => 'جاري الاتصال بـ $name عبر الشبكة المحلية...',
        'fr' => 'Connexion à $name sur le réseau local...',
        'es' => 'Conectando a $name en la red local...',
        'de' => 'Verbinde mit $name über LAN...',
        'ur' => 'مقامی نیٹ ورک پر $name سے رابطہ ہو رہا ہے...',
        _ => 'Connecting to $name over Local Network...',
      };

  String couldNotReachManualIp(String ip, int port) => switch (langCode) {
        'ar' => 'تعذّر الوصول إلى $ip:$port — تأكد أن الجهازين على نفس الشبكة وأن المستقبل في شاشة الاستقبال',
        'fr' => 'Impossible d’atteindre $ip:$port — vérifiez le Wi-Fi et l’écran Recevoir',
        'es' => 'No se pudo alcanzar $ip:$port — verifica la red y la pantalla Recibir',
        'de' => '$ip:$port nicht erreichbar — gleiches WLAN und Empfangsmodus prüfen',
        'ur' => '$ip:$port تک رسائی نہیں ہو سکی — یقینی بنائیں دونوں آلات ایک نیٹ ورک پر ہیں',
        _ => 'Could not reach $ip:$port — ensure both devices are on the same network and receiver is waiting',
      };

  String selectedItemsCount(int count) => switch (langCode) {
        'ar' => 'العناصر المحددة ($count)',
        'fr' => 'Éléments sélectionnés ($count)',
        'es' => 'Elementos seleccionados ($count)',
        'de' => 'Ausgewählte Elemente ($count)',
        'ur' => 'منتخب آئٹمز ($count)',
        _ => 'Selected Items ($count)',
      };

  String get foregroundTransferTitle => switch (langCode) {
        'ar' => 'OmdaShare — نقل جارٍ',
        'fr' => 'OmdaShare — Transfert en cours',
        'es' => 'OmdaShare — Transferencia activa',
        'de' => 'OmdaShare — Übertragung aktiv',
        'ur' => 'OmdaShare — منتقلی جاری ہے',
        _ => 'OmdaShare Transfer Active',
      };

  String foregroundTransferBody(int count, String speed) => switch (langCode) {
        'ar' => 'جارٍ نقل $count ملف ($speed)',
        'fr' => 'Transfert de $count fichier(s) ($speed)',
        'es' => 'Transfiriendo $count archivo(s) ($speed)',
        'de' => '$count Datei(en) werden übertragen ($speed)',
        'ur' => '$count فائلیں منتقل ہو رہی ہیں ($speed)',
        _ => 'Transferring $count files ($speed)',
      };

  String get notifSentTitle => switch (langCode) {
        'ar' => 'تم الإرسال',
        'fr' => 'Transfert terminé',
        'es' => 'Transferencia completada',
        'de' => 'Übertragung abgeschlossen',
        'ur' => 'بھیجنا مکمل ہوا',
        _ => 'Transfer Completed',
      };

  String get notifReceivedTitle => switch (langCode) {
        'ar' => 'تم استلام ملفات',
        'fr' => 'Fichiers reçus',
        'es' => 'Archivos recibidos',
        'de' => 'Dateien empfangen',
        'ur' => 'فائلیں موصول ہوئیں',
        _ => 'Files Received',
      };

  String notifSentBody(int count, String size, String peer) => switch (langCode) {
        'ar' => 'تم إرسال $count ملف ($size) إلى $peer بنجاح',
        'fr' => '$count fichier(s) ($size) envoyé(s) à $peer',
        'es' => '$count archivo(s) ($size) enviado(s) a $peer',
        'de' => '$count Datei(en) ($size) an $peer gesendet',
        'ur' => '$count فائلیں ($size) $peer کو بھیج دی گئیں',
        _ => 'Successfully sent $count files ($size) to $peer',
      };

  String notifReceivedBody(int count, String size, String peer) => switch (langCode) {
        'ar' => 'تم استلام $count ملف ($size) من $peer بنجاح',
        'fr' => '$count fichier(s) ($size) reçu(s) de $peer',
        'es' => '$count archivo(s) ($size) recibido(s) de $peer',
        'de' => '$count Datei(en) ($size) von $peer empfangen',
        'ur' => '$peer سے $count فائلیں ($size) موصول ہوئیں',
        _ => 'Successfully received $count files ($size) from $peer',
      };

  String get notifSendFailedTitle => switch (langCode) {
        'ar' => 'فشل الإرسال',
        'fr' => 'Échec du transfert',
        'es' => 'Error de envío',
        'de' => 'Senden fehlgeschlagen',
        'ur' => 'بھیجنے میں ناکامی',
        _ => 'Transfer Failed',
      };

  String get notifReceiveFailedTitle => switch (langCode) {
        'ar' => 'فشل الاستلام',
        'fr' => 'Échec de réception',
        'es' => 'Error de recepción',
        'de' => 'Empfang fehlgeschlagen',
        'ur' => 'وصولی میں ناکامی',
        _ => 'Receive Failed',
      };

  String notifFailedBody(String peer, String err) => switch (langCode) {
        'ar' => 'فشل النقل مع $peer: $err',
        'fr' => 'Échec avec $peer : $err',
        'es' => 'Transferencia con $peer fallida: $err',
        'de' => 'Übertragung mit $peer fehlgeschlagen: $err',
        'ur' => '$peer کے ساتھ منتقلی ناکام: $err',
        _ => 'Transfer with $peer failed: $err',
      };

  String get activating5GhzMobile => switch (langCode) {
        'ar' => 'جارٍ تفعيل قناة 5GHz على الموبايل...',
        'fr' => 'Activation du canal 5 GHz sur le mobile...',
        'es' => 'Activando canal 5 GHz en el móvil...',
        'de' => 'Aktiviere 5-GHz-Kanal am Smartphone...',
        'ur' => 'موبائل پر 5GHz چینل فعال ہو رہا ہے...',
        _ => 'Activating 5GHz channel on mobile...',
      };

  String get pairedSuccess => switch (langCode) {
        'ar' => 'تم الاتصال بنجاح',
        'fr' => 'Connecté avec succès',
        'es' => 'Conectado correctamente',
        'de' => 'Erfolgreich verbunden',
        'ur' => 'کامیابی سے رابطہ ہوگیا',
        _ => 'Connected successfully',
      };

  String get connectionFailed => switch (langCode) {
        'ar' => 'فشل الاتصال',
        'fr' => 'Échec de connexion',
        'es' => 'Error de conexión',
        'de' => 'Verbindung fehlgeschlagen',
        'ur' => 'رابطہ ناکام ہوگیا',
        _ => 'Connection failed',
      };

  String get wifiBlocking5GhzTitle => switch (langCode) {
        'ar' => 'الوايفاي مانع الاتصال السريع 5GHz',
        'fr' => 'Le Wi-Fi bloque le direct 5 GHz',
        'es' => 'El Wi-Fi bloquea el enlace directo 5 GHz',
        'de' => 'WLAN blockiert 5-GHz-Direktverbindung',
        'ur' => 'وائی فائی 5GHz ڈائریکٹ کنکشن روک رہا ہے',
        _ => 'Wi-Fi Blocked 5GHz Direct',
      };

  String get wifiBlocking5GhzBody => switch (langCode) {
        'ar' =>
          'موبايلك مرتبط حالياً بشبكة واي فاي تمنع الاتصال المباشر 5GHz.\n\n'
          'افصل الاتصال بشبكة الوايفاي الحالية (مع إبقاء زر الوايفاي شغال)، ثم امسح الكود مجدداً للنقل بأقصى سرعة.',
        'fr' =>
          'Votre téléphone est connecté à un réseau Wi-Fi qui bloque le direct 5 GHz.\n\n'
          'Déconnectez-vous du réseau Wi-Fi actuel (tout en gardant le Wi-Fi activé), puis scannez le code à nouveau.',
        'es' =>
          'Tu teléfono está conectado a una red Wi-Fi que bloquea la conexión directa de 5 GHz.\n\n'
          'Desconéctate de la red Wi-Fi actual (manteniendo el Wi-Fi encendido) y vuelve a escanear el código.',
        'de' =>
          'Dein Smartphone ist mit einem WLAN verbunden, das die direkte 5-GHz-Verbindung blockiert.\n\n'
          'Trenne die aktuelle WLAN-Verbindung (WLAN eingeschaltet lassen) und scanne den Code erneut.',
        'ur' =>
          'آپ کا فون اس وقت ایسے وائی فائی نیٹ ورک سے جڑا ہے جو 5GHz ڈائریکٹ کنکشن روک رہا ہے۔\n\n'
          'موجودہ وائی فائی نیٹ ورک سے منقطع ہو جائیں (وائی فائی آن رکھیں)، پھر کوڈ دوبارہ اسکین کریں۔',
        _ =>
          'Your phone is currently connected to a Wi-Fi network that blocks 5GHz Direct.\n\n'
          'Disconnect from the current Wi-Fi network (keep Wi-Fi turned ON), then scan the QR code again for full speed.',
      };

  String get check5GhzSupport => switch (langCode) {
        'ar' => 'فحص دعم 5GHz',
        'fr' => 'Vérifier le support 5 GHz',
        'es' => 'Comprobar soporte 5 GHz',
        'de' => '5-GHz-Unterstützung prüfen',
        'ur' => '5GHz سپورٹ چیک کریں',
        _ => 'Check 5GHz support',
      };

  String get checking5Ghz => switch (langCode) {
        'ar' => 'جاري فحص بطاقة الواي فاي...',
        'fr' => 'Vérification de la puce Wi-Fi...',
        'es' => 'Comprobando adaptador Wi-Fi...',
        'de' => 'WLAN-Adapter wird geprüft...',
        'ur' => 'وائی فائی چپ چیک ہو رہی ہے...',
        _ => 'Checking Wi-Fi hardware...',
      };

  String get supports5GhzYes => switch (langCode) {
        'ar' => 'الجهاز يدعم 5GHz',
        'fr' => 'Cet appareil prend en charge 5 GHz',
        'es' => 'Este dispositivo admite 5 GHz',
        'de' => 'Dieses Gerät unterstützt 5 GHz',
        'ur' => 'یہ ڈیوائس 5GHz کو سپورٹ کرتی ہے',
        _ => 'Device supports 5GHz',
      };

  String get supports5GhzNo => switch (langCode) {
        'ar' => 'الجهاز لا يدعم 5GHz (2.4GHz فقط)',
        'fr' => '5 GHz non pris en charge (2,4 GHz uniquement)',
        'es' => 'No admite 5 GHz (solo 2.4 GHz)',
        'de' => 'Kein 5 GHz unterstützt (nur 2,4 GHz)',
        'ur' => '5GHz سپورٹ نہیں ہے (صرف 2.4GHz)',
        _ => '5GHz not supported (2.4GHz only)',
      };

  String get check5GhzUnavailable => switch (langCode) {
        'ar' => 'تعذّر فحص دعم 5GHz على هذا الجهاز',
        'fr' => 'Impossible de vérifier le support 5 GHz',
        'es' => 'No se pudo comprobar el soporte 5 GHz',
        'de' => '5-GHz-Prüfung nicht verfügbar',
        'ur' => '5GHz سپورٹ چیک نہیں ہو سکی',
        _ => 'Could not check 5GHz support on this device',
      };

  String get enableWifiToCheck5Ghz => switch (langCode) {
        'ar' => 'شغّل الواي فاي ثم أعد الفحص للحصول على نتيجة دقيقة.',
        'fr' => 'Activez le Wi-Fi puis revérifiez pour un résultat précis.',
        'es' => 'Activa el Wi-Fi y vuelve a comprobar para un resultado exacto.',
        'de' => 'WLAN aktivieren und erneut prüfen für ein genaues Ergebnis.',
        'ur' => 'درست نتیجے کے لیے وائی فائی آن کر کے دوبارہ چیک کریں۔',
        _ => 'Turn on Wi-Fi and recheck for an accurate result.',
      };

  String get currentBandLabel => switch (langCode) {
        'ar' => 'النطاق الحالي',
        'fr' => 'Bande actuelle',
        'es' => 'Banda actual',
        'de' => 'Aktuelles Band',
        'ur' => 'موجودہ بینڈ',
        _ => 'Current band',
      };

  String get linkSpeedLabel => switch (langCode) {
        'ar' => 'سرعة الرابط',
        'fr' => 'Vitesse du lien',
        'es' => 'Velocidad de enlace',
        'de' => 'Verbindungsrate',
        'ur' => 'لنک اسپیڈ',
        _ => 'Link speed',
      };

  String get supports5GhzOn24Note => switch (langCode) {
        'ar' => 'الجهاز يدعم 5GHz لكنه متصل حالياً بشبكة 2.4GHz.',
        'fr' => '5 GHz pris en charge, mais actuellement connecté en 2,4 GHz.',
        'es' => 'Admite 5 GHz, pero actualmente está conectado en 2.4 GHz.',
        'de' => '5 GHz wird unterstützt, aktuell aber mit 2,4 GHz verbunden.',
        'ur' => '5GHz سپورٹ ہے مگر فی الحال 2.4GHz نیٹ ورک سے جڑا ہے۔',
        _ => '5GHz is supported, though currently connected on 2.4GHz.',
      };

  String get recheckBtn => switch (langCode) {
        'ar' => 'إعادة الفحص',
        'fr' => 'Revérifier',
        'es' => 'Reintentar',
        'de' => 'Erneut prüfen',
        'ur' => 'دوبارہ چیک کریں',
        _ => 'Recheck',
      };

  String get switchTo24GhzBtn => switch (langCode) {
        'ar' => 'تبديل إلى 2.4GHz (للأجهزة القديمة)',
        'fr' => 'Passer en 2,4 GHz (anciens appareils)',
        'es' => 'Cambiar a 2.4 GHz (dispositivos antiguos)',
        'de' => 'Zu 2,4 GHz wechseln (ältere Geräte)',
        'ur' => '2.4GHz پر سوئچ کریں (پرانے آلات)',
        _ => 'Switch to 2.4GHz (older devices)',
      };

  String get switchTo5GhzBtn => switch (langCode) {
        'ar' => 'تبديل إلى 5GHz',
        'fr' => 'Passer en 5 GHz',
        'es' => 'Cambiar a 5 GHz',
        'de' => 'Zu 5 GHz wechseln',
        'ur' => '5GHz پر سوئچ کریں',
        _ => 'Switch to 5GHz',
      };

  String get connectedSame5GhzWifi => switch (langCode) {
        'ar' => 'تم الاتصال تلقائياً عبر شبكة واي فاي 5GHz',
        'fr' => 'Connecté automatiquement via Wi-Fi 5 GHz',
        'es' => 'Conectado automáticamente por Wi-Fi 5 GHz',
        'de' => 'Automatisch über 5-GHz-WLAN verbunden',
        'ur' => '5GHz وائی فائی کے ذریعے خودکار رابطہ ہوگیا',
        _ => 'Connected automatically via 5GHz Wi-Fi',
      };

  String get connectedFallbackWifi => switch (langCode) {
        'ar' => 'تم الاتصال تلقائياً عبر شبكة الواي فاي الحالية',
        'fr' => 'Connecté automatiquement via le Wi-Fi actuel',
        'es' => 'Conectado automáticamente por el Wi-Fi actual',
        'de' => 'Automatisch über das aktuelle WLAN verbunden',
        'ur' => 'موجودہ وائی فائی کے ذریعے خودکار رابطہ ہوگیا',
        _ => 'Connected automatically via current Wi-Fi',
      };

  String get deviceNo5GhzSwitchReceiver24 => switch (langCode) {
        'ar' =>
          'هذا الجهاز لا يدعم 5GHz — بدّل المستقبِل إلى 2.4GHz ثم امسح الكود مجدداً.',
        'fr' =>
          'Cet appareil ne gère pas 5 GHz — passez le récepteur en 2,4 GHz puis rescannez.',
        'es' =>
          'Este dispositivo no admite 5 GHz — cambia el receptor a 2.4 GHz y escanea de nuevo.',
        'de' =>
          'Dieses Gerät unterstützt kein 5 GHz — Empfänger auf 2,4 GHz umschalten und erneut scannen.',
        'ur' =>
          'یہ ڈیوائس 5GHz کو سپورٹ نہیں کرتی — وصول کنندہ کو 2.4GHz پر تبدیل کر کے دوبارہ اسکین کریں۔',
        _ =>
          'This device does not support 5GHz — switch the receiver to 2.4GHz and scan again.',
      };

  String get openWifiPanelBtn => switch (langCode) {
        'ar' => 'فتح لوحة الواي فاي',
        'fr' => 'Ouvrir le panneau Wi-Fi',
        'es' => 'Abrir panel Wi-Fi',
        'de' => 'WLAN-Panel öffnen',
        'ur' => 'وائی فائی پینل کھولیں',
        _ => 'Open Wi-Fi panel',
      };

  String get manualWifiSheetHint => switch (langCode) {
        'ar' =>
          'تم نسخ كلمة المرور — اضغط فتح الواي فاي واختر الشبكة، وسيبدأ النقل تلقائياً فور الاتصال.',
        'fr' =>
          'Mot de passe copié — ouvrez le Wi-Fi et choisissez le réseau pour démarrer automatiquement.',
        'es' =>
          'Contraseña copiada — abre el Wi-Fi y elige la red; la transferencia empezará automáticamente.',
        'de' =>
          'Passwort kopiert — öffne das WLAN und wähle das Netzwerk; die Übertragung startet automatisch.',
        'ur' =>
          'پاس ورڈ کاپی ہوگیا — وائی فائی پینل کھول کر نیٹ ورک منتخب کریں، رابطے پر منتقلی خودکار شروع ہوگی۔',
        _ =>
          'Password copied — open Wi-Fi and select this network. Transfer starts automatically once connected.',
      };

  String get connectedAutoStarting => switch (langCode) {
        'ar' => 'تم الاتصال! جاري بدء النقل...',
        'fr' => 'Connecté ! Démarrage du transfert...',
        'es' => '¡Conectado! Iniciando transferencia...',
        'de' => 'Verbunden! Übertragung startet...',
        'ur' => 'رابطہ ہوگیا! منتقلی شروع ہو رہی ہے...',
        _ => 'Connected! Starting transfer...',
      };

  String get copiedLabel => switch (langCode) {
        'ar' => 'تم النسخ',
        'fr' => 'Copié',
        'es' => 'Copiado',
        'de' => 'Kopiert',
        'ur' => 'کاپی ہوگیا',
        _ => 'Copied',
      };

  String get sendViaCurrentWifiBtn => switch (langCode) {
        'ar' => 'إرسال عبر الواي فاي الحالي',
        'fr' => 'Envoyer via le Wi-Fi actuel',
        'es' => 'Enviar por el Wi-Fi actual',
        'de' => 'Über aktuelles WLAN senden',
        'ur' => 'موجودہ وائی فائی سے بھیجیں',
        _ => 'Send via current Wi-Fi',
      };

  // ── Support the Developer (Desktop) ──────────────────────────────────────
  String get supportTitle => tr('supportTitle');
  String get supportScreenTitle => tr('supportScreenTitle');
  String get supportHeadline => tr('supportHeadline');
  String get supportBody => tr('supportBody');
  String get supportSelectCountry => tr('supportSelectCountry');
  String get supportInstaPayDesc => tr('supportInstaPayDesc');
  String get supportAirtmDesc => tr('supportAirtmDesc');
  String get supportOpenInstaPay => tr('supportOpenInstaPay');
  String get supportOpenAirtm => tr('supportOpenAirtm');
  String get supportSwitchToAirtm => tr('supportSwitchToAirtm');
  String get supportSwitchToInstaPay => tr('supportSwitchToInstaPay');
  String get supportScanHint => tr('supportScanHint');
  String get supportLinkCopied => tr('supportLinkCopied');
}
