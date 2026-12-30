# PocketMCU — App Android (Flutter)

App Flutter (`name: pocketmcu`, Android `applicationId: com.wdominic.pocketmcu`) para conectar, monitorear, controlar, graficar y flashear **ESP32 / S2 / S3 / C3 / C6 / C2 / H2**, **Raspberry Pi Pico (RP2040 / Pico W / Pico 2 / Pico 2 W)** y **Arduino Uno/Nano** por **USB OTG** y **BLE**.

## Arquitectura (`lib/`)

Estructura **Feature-First + Core** con **Riverpod** y separación estricta de estado (DAG acíclico: `core/` no importa `features/`, verificado en CI):

```text
lib/
├── main.dart                         # Punto de entrada (PocketMcuApp) e hidratación de preferencias
├── app/
│   └── app_shell.dart                # AppBar (logo, ES/EN, tema, estado), banner y NavigationBar
├── core/
│   ├── models/                       # BoardType, FlashMode, ArduinoFlashProfile, protocolo JSON
│   ├── platform/                     # AppPlatformService (SharedPreferences + FLAG_KEEP_SCREEN_ON)
│   ├── transport/                    # SerialTransport, BleOtaLink, UsbSerialService, BleUuids, BleService
│   ├── theme/                        # LabTheme (Hardware Lab oscuro/claro persistido)
│   ├── l10n/                         # AppStrings (ES/EN persistido, cero dependencias extra)
│   └── widgets/                      # Componentes reutilizables (LabCard, LabStatusPill, etc.)
└── features/
    ├── connection/                   # ConnectionController + modal USB OTG / BLE
    ├── terminal/                     # TerminalController + TerminalPage (autoscroll, HEX, copiar log)
    ├── control/                      # DeviceControlController + ControlPage + ActuatorTile
    ├── charts/                       # ChartsController + ChartsPage (fl_chart, copiar CSV)
    └── flasher/
        ├── protocols/                # FlashProgress + esp32/, pico/, arduino/
        ├── state/                    # FlasherController (selección de archivos + 4 flasheadores)
        └── presentation/             # FlasherPage + secciones por placa
```

## Convención importante (Flutter 3.50)

En este entorno se importa **`package:material_ui/material_ui.dart`** en lugar de `package:flutter/material.dart`. Además, `material_ui` ya re-exporta `FontFeature`, por lo que no hace falta importar `dart:ui`.

## Comandos de desarrollo

Ejecuta desde la carpeta `app/`:

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

Los APKs resultantes se generan en `build/app/outputs/flutter-apk/` (`app-arm64-v8a-release.apk` y `app-armeabi-v7a-release.apk`) y no se versionan en git; al publicar un Release, GitHub Actions los compila y adjunta automáticamente.

## Firma de release (Android)

- **Local:** copia `android/key.properties.example` a `android/key.properties` y apunta a tu `.jks`/`.keystore`. Si no existe, Gradle usa automáticamente la firma `debug` para pruebas locales.
- **CI / Releases:** `.github/workflows/attach-release-assets.yml` lee los secretos `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` y `ANDROID_KEY_PASSWORD` (y los elimina al terminar el job).
- **Idioma en protocolos:** todos los parsers, transportes y flasheadores aceptan el flag opcional `isEn` (por defecto `false` = español) para localizar también etapas, logs y errores cuando la app está en inglés.
