import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Persisted lightweight app settings stored in Android SharedPreferences
/// (`pocketmcu_prefs`) without extra pubspec dependencies.
class AppPreferences {
  const AppPreferences({
    this.languageCode,
    this.themeModeName,
    this.baudRate,
  });

  final String? languageCode;
  final String? themeModeName;
  final int? baudRate;
}

/// Thin bridge over `MethodChannel('com.wdominic.pocketmcu/platform')` for
/// native `SharedPreferences` persistence and `FLAG_KEEP_SCREEN_ON` wakelock.
class AppPlatformService {
  AppPlatformService([MethodChannel? channel])
      : _channel = channel ?? defaultChannel;

  static const MethodChannel defaultChannel =
      MethodChannel('com.wdominic.pocketmcu/platform');

  final MethodChannel _channel;

  Future<AppPreferences> loadPreferences() async {
    try {
      final raw =
          await _channel.invokeMethod<Map<Object?, Object?>>('getPreferences');
      if (raw == null) return const AppPreferences();
      final lang = raw['language'];
      final theme = raw['themeMode'];
      final baud = raw['baudRate'];
      return AppPreferences(
        languageCode: lang is String ? lang : null,
        themeModeName: theme is String ? theme : null,
        baudRate: baud is int ? baud : (baud is num ? baud.toInt() : null),
      );
    } on MissingPluginException {
      return const AppPreferences();
    } on PlatformException {
      return const AppPreferences();
    }
  }

  Future<void> setLanguageCode(String code) =>
      _setPreference('language', code);

  Future<void> setThemeModeName(String modeName) =>
      _setPreference('themeMode', modeName);

  Future<void> setBaudRate(int baud) => _setPreference('baudRate', baud);

  Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _channel.invokeMethod<void>(
        'setKeepScreenOn',
        <String, Object>{'enabled': enabled},
      );
    } on MissingPluginException {
      // Ignored in unit/widget tests or non-Android hosts.
    } on PlatformException {
      // Non-fatal UI flag toggle.
    }
  }

  Future<void> _setPreference(String key, Object value) async {
    try {
      await _channel.invokeMethod<void>(
        'setPreference',
        <String, Object>{'key': key, 'value': value},
      );
    } on MissingPluginException {
      // Ignored in unit/widget tests or non-Android hosts.
    } on PlatformException {
      // Non-fatal preference write.
    }
  }
}

final appPlatformServiceProvider = Provider<AppPlatformService>(
  (ref) => AppPlatformService(),
);

final initialPreferencesProvider = Provider<AppPreferences>(
  (ref) => const AppPreferences(),
);
