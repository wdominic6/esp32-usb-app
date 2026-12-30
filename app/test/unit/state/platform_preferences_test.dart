import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocketmcu/core/l10n/app_strings.dart';
import 'package:pocketmcu/core/platform/app_platform_service.dart';
import 'package:pocketmcu/core/theme/lab_theme.dart';
import 'package:pocketmcu/features/connection/state/connection_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = AppPlatformService.defaultChannel;
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'getPreferences') {
        return <String, Object?>{
          'language': 'en',
          'themeMode': 'dark',
          'baudRate': 230400,
        };
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('AppPlatformService', () {
    test('returns defaults gracefully on MissingPluginException', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw MissingPluginException('No implementation');
      });

      final service = AppPlatformService();
      final prefs = await service.loadPreferences();
      expect(prefs.languageCode, isNull);
      expect(prefs.themeModeName, isNull);
      expect(prefs.baudRate, isNull);

      await service.setLanguageCode('en');
      await service.setThemeModeName('dark');
      await service.setBaudRate(460800);
      await service.setKeepScreenOn(true);
    });

    test('invokes expected platform channel methods and payloads', () async {
      final service = AppPlatformService();
      final prefs = await service.loadPreferences();
      expect(prefs.languageCode, 'en');
      expect(prefs.themeModeName, 'dark');
      expect(prefs.baudRate, 230400);

      await service.setLanguageCode('es');
      await service.setThemeModeName('light');
      await service.setBaudRate(460800);
      await service.setKeepScreenOn(true);
      await service.setKeepScreenOn(false);

      expect(calls.map((c) => c.method).toList(), [
        'getPreferences',
        'setPreference',
        'setPreference',
        'setPreference',
        'setKeepScreenOn',
        'setKeepScreenOn',
      ]);
      expect(calls[1].arguments, {'key': 'language', 'value': 'es'});
      expect(calls[2].arguments, {'key': 'themeMode', 'value': 'light'});
      expect(calls[3].arguments, {'key': 'baudRate', 'value': 460800});
      expect(calls[4].arguments, {'enabled': true});
      expect(calls[5].arguments, {'enabled': false});
    });
  });

  group('Preferences hydration & persistence', () {
    test('hydrates language, themeMode, and valid baudRate and persists updates',
        () async {
      final container = ProviderContainer(
        overrides: [
          initialPreferencesProvider.overrideWithValue(
            const AppPreferences(
              languageCode: 'en',
              themeModeName: 'dark',
              baudRate: 230400,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(appLanguageProvider), AppLanguage.en);
      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(container.read(connectionProvider).baudRate, 230400);

      container.read(appLanguageProvider.notifier).toggle();
      container.read(themeModeProvider.notifier).setMode(ThemeMode.light);
      await container.read(connectionProvider.notifier).setBaudRate(460800);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(appLanguageProvider), AppLanguage.es);
      expect(container.read(themeModeProvider), ThemeMode.light);
      expect(container.read(connectionProvider).baudRate, 460800);

      final prefWrites = calls
          .where((c) => c.method == 'setPreference')
          .map((c) => c.arguments)
          .toList();
      expect(prefWrites, containsAll([
        {'key': 'language', 'value': 'es'},
        {'key': 'themeMode', 'value': 'light'},
        {'key': 'baudRate', 'value': 460800},
      ]));
    });

    test('falls back to 115200 when persisted baudRate is unsupported', () {
      final container = ProviderContainer(
        overrides: [
          initialPreferencesProvider.overrideWithValue(
            const AppPreferences(baudRate: 12345),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(connectionProvider).baudRate, 115200);
    });
  });

  group('Wakelock during flashing', () {
    test(
        'enables keepScreenOn on beginFlashing and clears it on syncAfterFlashing (USB and BLE OTA)',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final conn = container.read(connectionProvider.notifier);
      conn.beginFlashing();
      await Future<void>.delayed(Duration.zero);
      conn.syncAfterFlashing(wasBleOta: false);
      await Future<void>.delayed(Duration.zero);

      conn.beginFlashing();
      await Future<void>.delayed(Duration.zero);
      conn.syncAfterFlashing(wasBleOta: true);
      await Future<void>.delayed(Duration.zero);

      final wakeCalls = calls
          .where((c) => c.method == 'setKeepScreenOn')
          .map((c) => (c.arguments as Map)['enabled'])
          .toList();
      expect(wakeCalls, [true, false, true, false]);
    });

    test('clears keepScreenOn if container is disposed while flashing',
        () async {
      final container = ProviderContainer();
      container.read(connectionProvider.notifier).beginFlashing();
      await Future<void>.delayed(Duration.zero);
      container.dispose();
      await Future<void>.delayed(Duration.zero);

      final wakeCalls = calls
          .where((c) => c.method == 'setKeepScreenOn')
          .map((c) => (c.arguments as Map)['enabled'])
          .toList();
      expect(wakeCalls, [true, false]);
    });
  });
}
