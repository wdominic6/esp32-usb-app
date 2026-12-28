import 'package:esp32_usb_app/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders ESP / Pico / Arduino app with all 4 tabs and 3 flasher modes',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(child: Esp32UsbApp()));
    await tester.pump();

    expect(find.text('ESP / Pico / Arduino'), findsOneWidget);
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
}
