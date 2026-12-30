import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app_shell.dart';
import 'core/platform/app_platform_service.dart';
import 'core/theme/lab_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final initialPrefs = await AppPlatformService().loadPreferences();
  runApp(
    ProviderScope(
      overrides: [
        initialPreferencesProvider.overrideWithValue(initialPrefs),
      ],
      child: const PocketMcuApp(),
    ),
  );
}

class PocketMcuApp extends ConsumerWidget {
  const PocketMcuApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'PocketMCU',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: LabTheme.light(),
      darkTheme: LabTheme.dark(),
      home: const AppShell(),
    );
  }
}
