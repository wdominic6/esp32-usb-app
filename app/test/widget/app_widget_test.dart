import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocketmcu/core/theme/lab_theme.dart';
import 'package:pocketmcu/main.dart';

void main() {
  testWidgets(
      'renders PocketMCU app with logo, all 4 tabs and 3 flasher modes',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(child: PocketMcuApp()));
    await tester.pump();

    expect(find.text('PocketMCU'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);
    expect(find.text('Control'), findsOneWidget);
    expect(find.text('Gráficas'), findsOneWidget);
    expect(find.text('Flashear'), findsOneWidget);

    await tester.tap(find.text('Flashear'));
    await tester.pumpAndSettle();
    expect(find.text('ESP32 (.bin)'), findsOneWidget);
    expect(find.text('Pico (.uf2)'), findsOneWidget);
    expect(find.text('Arduino (.hex)'), findsOneWidget);
  });

  testWidgets('navigates all tabs and flasher sub-modes without errors',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(child: PocketMcuApp()));
    await tester.pump();

    // Terminal defaults
    expect(find.text('Autoscroll'), findsOneWidget);
    expect(find.text('HEX'), findsOneWidget);

    // Control tab
    await tester.tap(find.text('Control'));
    await tester.pumpAndSettle();
    expect(find.text('LED integrado'), findsOneWidget);
    expect(find.text('Relé 1'), findsOneWidget);
    expect(find.text('Relé 2'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Telemetría automática'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Telemetría automática'), findsOneWidget);

    // Charts tab (empty state)
    await tester.tap(find.text('Gráficas'));
    await tester.pumpAndSettle();
    expect(find.text('Esperando telemetría…'), findsOneWidget);

    // Flasher tab sub-modes
    await tester.tap(find.text('Flashear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BLE OTA'));
    await tester.pumpAndSettle();
    expect(find.text('Estado de OTA por BLE'), findsOneWidget);

    await tester.tap(find.text('Pico (.uf2)'));
    await tester.pumpAndSettle();
    expect(find.text('Archivo de firmware (.uf2)'), findsOneWidget);

    await tester.tap(find.text('Arduino (.hex)'));
    await tester.pumpAndSettle();
    expect(find.text('Bootloader Arduino (STK500v1)'), findsOneWidget);
  });

  testWidgets('toggles between dark and light lab themes from AppBar',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const PocketMcuApp(),
      ),
    );
    await tester.pump();

    expect(container.read(themeModeProvider), ThemeMode.system);
    await tester.tap(find.byTooltip('Cambiar tema'));
    await tester.pumpAndSettle();
    final afterFirst = container.read(themeModeProvider);
    expect(afterFirst, anyOf(ThemeMode.dark, ThemeMode.light));

    await tester.tap(find.byTooltip('Cambiar tema'));
    await tester.pumpAndSettle();
    expect(
      container.read(themeModeProvider),
      afterFirst == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
    );
  });

  testWidgets('opens connection modal and switches between USB OTG and BLE',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(child: PocketMcuApp()));
    await tester.pump();

    await tester.tap(find.text('Desconectado'));
    await tester.pumpAndSettle();
    expect(find.text('Conexión USB OTG'), findsOneWidget);
    expect(find.text('USB OTG'), findsOneWidget);
    expect(find.text('BLE (Sin cables)'), findsOneWidget);

    await tester.tap(find.text('BLE (Sin cables)'));
    await tester.pumpAndSettle();
    expect(find.text('Conexión BLE (sin cables)'), findsOneWidget);
    expect(find.text('Buscar BLE'), findsOneWidget);
  });

  testWidgets(
      'switches UI language between Spanish and English across all screens and modal',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(child: PocketMcuApp()));
    await tester.pump();

    // Default Spanish
    expect(find.text('ES'), findsOneWidget);
    expect(find.text('Gráficas'), findsOneWidget);
    expect(find.text('Flashear'), findsOneWidget);
    expect(find.text('Desconectado'), findsOneWidget);

    // Switch to English
    await tester.tap(find.text('ES'));
    await tester.pumpAndSettle();
    expect(find.text('EN'), findsOneWidget);
    expect(find.text('Charts'), findsOneWidget);
    expect(find.text('Flash'), findsOneWidget);
    expect(find.text('Disconnected'), findsOneWidget);
    expect(find.text('No messages yet.'), findsOneWidget);

    // Control tab in English
    await tester.tap(find.text('Control'));
    await tester.pumpAndSettle();
    expect(find.text('Onboard LED'), findsOneWidget);
    expect(find.text('Relay 1'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Automatic telemetry'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Automatic telemetry'), findsOneWidget);

    // Charts tab in English
    await tester.tap(find.text('Charts'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for telemetry…'), findsOneWidget);

    // Flash tab in English
    await tester.tap(find.text('Flash'));
    await tester.pumpAndSettle();
    expect(find.text('ESP32 flashing method'), findsOneWidget);
    expect(find.text('App only (0x10000)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Ready to flash'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Ready to flash'), findsOneWidget);

    // Connection modal in English
    await tester.tap(find.text('Disconnected'));
    await tester.pumpAndSettle();
    expect(find.text('USB OTG Connection'), findsOneWidget);
    expect(find.text('BLE (Wireless)'), findsOneWidget);
    await tester.tap(find.text('BLE (Wireless)'));
    await tester.pumpAndSettle();
    expect(find.text('Scan BLE'), findsOneWidget);

    // Close modal & switch back to Spanish
    Navigator.of(tester.element(find.text('Scan BLE'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text('ES'), findsOneWidget);
    expect(find.text('Gráficas'), findsOneWidget);
    expect(find.text('Flashear'), findsOneWidget);
  });
}
