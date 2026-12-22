import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/controllers/transfer_controller.dart';
import 'package:omdashare/core/app_strings.dart';
import 'package:omdashare/core/l10n_data.dart';
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/services/settings_service.dart';
import 'package:omdashare/ui/screens/paired_session_screen.dart';
import 'package:omdashare/ui/widgets/app_ui.dart';

void main() {
  const langs = ['ar', 'en', 'fr', 'es', 'de', 'ur'];

  test('All kOmdaShareL10n entries have non-empty strings for all 6 languages', () {
    expect(kOmdaShareL10n, isNotEmpty);

    for (final entry in kOmdaShareL10n.entries) {
      for (final lang in langs) {
        final value = entry.value[lang];
        expect(
          value,
          isNotNull,
          reason: 'Key "${entry.key}" is missing language "$lang"',
        );
        expect(
          value!.trim(),
          isNotEmpty,
          reason: 'Key "${entry.key}" has empty text for "$lang"',
        );
      }
    }
  });

  test('AppStrings marks Arabic and Urdu as RTL and European languages as LTR', () {
    expect(AppStrings.fromLocale(const Locale('ar')).isRtl, isTrue);
    expect(AppStrings.fromLocale(const Locale('ur')).isRtl, isTrue);

    expect(AppStrings.fromLocale(const Locale('en')).isRtl, isFalse);
    expect(AppStrings.fromLocale(const Locale('fr')).isRtl, isFalse);
    expect(AppStrings.fromLocale(const Locale('es')).isRtl, isFalse);
    expect(AppStrings.fromLocale(const Locale('de')).isRtl, isFalse);
  });

  test('Parameterized AppStrings helpers produce non-empty values for all 6 languages', () {
    for (final lang in langs) {
      final s = AppStrings.fromLocale(Locale(lang));
      expect(s.filesCountLabel(3), isNotEmpty);
      expect(s.filesSelectedLabel(2), isNotEmpty);
      expect(s.sendingToPeer('Pixel 8'), contains('Pixel 8'));
      expect(s.receivingFromPeer('Windows PC'), contains('Windows PC'));
      expect(s.inboundWantsToSend('Sender', 4), contains('Sender'));
      expect(s.notifSentBody(2, '10 MB', 'Phone'), contains('Phone'));
      expect(s.notifFailedBody('Phone', 'Timeout'), contains('Timeout'));
    }
  });

  testWidgets('Direction-aware icons and UnitText isolate RTL vs LTR correctly', (tester) async {
    Future<void> pumpLocale(Locale locale) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const Scaffold(
            body: Column(
              children: [
                AppBackIcon(),
                AppForwardArrow(),
                AppChevron(),
                UnitText('192.168.1.42:53318'),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    // Arabic (RTL)
    await pumpLocale(const Locale('ar'));
    expect(find.byIcon(Icons.arrow_forward_ios_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left_rounded), findsOneWidget);
    final arIpText = tester.widget<Text>(find.text('192.168.1.42:53318'));
    expect(arIpText.textDirection, TextDirection.ltr);

    // Urdu (RTL — must share full RTL arrow mirroring with Arabic)
    await pumpLocale(const Locale('ur'));
    expect(find.byIcon(Icons.arrow_forward_ios_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left_rounded), findsOneWidget);
    final urIpText = tester.widget<Text>(find.text('192.168.1.42:53318'));
    expect(urIpText.textDirection, TextDirection.ltr);

    // English (LTR)
    await pumpLocale(const Locale('en'));
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
  });

  testWidgets('DeviceSvgIcon and PinCodeBoxes render properly', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              DeviceSvgIcon(deviceType: DeviceType.phone),
              DeviceSvgIcon(deviceType: DeviceType.desktop),
              PinCodeBoxes(code: '123456', isDark: false),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(DeviceSvgIcon), findsNWidgets(2));
    expect(find.text('1'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
  });

  testWidgets('PairedSessionScreen pops cleanly with above routes when disconnected', (tester) async {
    final controller = TransferController(settingsService: SettingsService());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                const Text('HOME_ROOT'),
                ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PairedSessionScreen(controller: controller),
                      ),
                    );
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const Scaffold(body: Text('TOP_ROUTE')),
                      ),
                    );
                  },
                  child: const Text('OPEN'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(find.text('HOME_ROOT'), findsOneWidget);
    expect(find.byType(PairedSessionScreen), findsNothing);
    expect(find.text('TOP_ROUTE'), findsNothing);
    expect(PairedSessionScreen.isOpen, isFalse);
  });
}
