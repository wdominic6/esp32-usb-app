import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'theme/lab_theme.dart';
import 'ui/home_page.dart';

void main() {
  runApp(const ProviderScope(child: Esp32UsbApp()));
}

class Esp32UsbApp extends ConsumerWidget {
  const Esp32UsbApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'ESP / Pico / Arduino',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: LabTheme.light(),
      darkTheme: LabTheme.dark(),
      home: const HomePage(),
    );
  }
}
