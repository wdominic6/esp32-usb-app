import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/flash_options.dart';
import '../platform/app_platform_service.dart';

enum AppLanguage {
  es('ES', 'Español'),
  en('EN', 'English');

  const AppLanguage(this.code, this.label);
  final String code;
  final String label;
}

class AppLanguageNotifier extends Notifier<AppLanguage> {
  @override
  AppLanguage build() {
    final saved = ref.read(initialPreferencesProvider).languageCode;
    return saved == AppLanguage.en.name ? AppLanguage.en : AppLanguage.es;
  }

  void setLanguage(AppLanguage language) {
    state = language;
    unawaited(
      ref.read(appPlatformServiceProvider).setLanguageCode(language.name),
    );
  }

  void toggle() {
    setLanguage(state == AppLanguage.es ? AppLanguage.en : AppLanguage.es);
  }
}

final appLanguageProvider =
    NotifierProvider<AppLanguageNotifier, AppLanguage>(AppLanguageNotifier.new);

final appStringsProvider = Provider<AppStrings>((ref) {
  return AppStrings(ref.watch(appLanguageProvider));
});

/// Type-safe Spanish / English strings for PocketMCU with zero extra dependencies.
class AppStrings {
  const AppStrings(this.lang);

  final AppLanguage lang;

  bool get isEn => lang == AppLanguage.en;

  // AppBar & Status
  String get toggleLanguageTooltip =>
      isEn ? 'Switch language to Español' : 'Cambiar idioma a English';
  String get toggleThemeTooltip => isEn ? 'Toggle theme' : 'Cambiar tema';
  String get resetBoardTooltip => isEn ? 'Reset board' : 'Reiniciar placa';
  String get statusDisconnected => isEn ? 'Disconnected' : 'Desconectado';
  String get statusConnecting => isEn ? 'Connecting…' : 'Conectando…';
  String get statusFlashing => isEn ? 'Flashing…' : 'Flasheando…';

  // Home banners & Navigation
  String bootselBanner(String chipLabel) => isEn
      ? 'Raspberry Pi Pico detected in BOOTSEL mode ($chipLabel). Go to Flash to upload a .uf2.'
      : 'Raspberry Pi Pico detectada en modo BOOTSEL ($chipLabel). Ve a Flashear para cargar un .uf2.';
  String get connectPromptBanner => isEn
      ? 'Connect your ESP32, Raspberry Pi Pico or Arduino via USB OTG or BLE.'
      : 'Conecta tu ESP32, Raspberry Pi Pico o Arduino por USB OTG o BLE.';
  String get goToFlash => isEn ? 'Go to Flash' : 'Ir a Flashear';
  String get connect => isEn ? 'Connect' : 'Conectar';
  String get tabTerminal => 'Terminal';
  String get tabControl => 'Control';
  String get tabCharts => isEn ? 'Charts' : 'Gráficas';
  String get tabFlash => isEn ? 'Flash' : 'Flashear';

  // Connection Modal (_DevicePickerSheet)
  String get usbConnectionTitle =>
      isEn ? 'USB OTG Connection' : 'Conexión USB OTG';
  String get bleConnectionTitle =>
      isEn ? 'BLE Connection (wireless)' : 'Conexión BLE (sin cables)';
  String get disconnect => isEn ? 'Disconnect' : 'Desconectar';
  String get usbOtgLabel => 'USB OTG';
  String get bleWirelessLabel => isEn ? 'BLE (Wireless)' : 'BLE (Sin cables)';
  String get baudRateLabel => isEn ? 'Baud rate:' : 'Velocidad (baud):';
  String get scanAgainTooltip => isEn ? 'Scan again' : 'Buscar de nuevo';
  String get picoBootselTitle =>
      isEn ? 'Pico in BOOTSEL mode' : 'Pico en modo BOOTSEL';
  String get flashUf2Button => isEn ? 'Flash .uf2' : 'Flashear .uf2';
  String detectedPortsHeader(int count) =>
      isEn ? 'Detected ports ($count)' : 'Puertos detectados ($count)';
  String get noUsbPortsMessage => isEn
      ? 'No USB serial port detected.\n'
          'Connect your ESP32, Raspberry Pi Pico or Arduino with an OTG cable.'
      : 'No se detectó ningún puerto USB serial.\n'
          'Conecta tu ESP32, Raspberry Pi Pico o Arduino con cable OTG.';
  String get activeLabel => isEn ? 'Active' : 'Activo';
  String get stopScan => isEn ? 'Stop scan' : 'Detener escaneo';
  String get scanBle => isEn ? 'Scan BLE' : 'Buscar BLE';
  String get bleCompatibilityNote => isEn
      ? 'Compatible with ESP32 (NUS + OTA), Pico W / 2 W (NUS) and Arduino Uno/Nano with HM-10 or JDY-23 module.'
      : 'Compatible con ESP32 (NUS + OTA), Pico W / 2 W (NUS) y Arduino Uno/Nano con módulo HM-10 o JDY-23.';
  String nearbyBleHeader(int count) =>
      isEn ? 'Nearby BLE devices ($count)' : 'Dispositivos BLE cercanos ($count)';
  String get scanningBleMessage => isEn
      ? 'Scanning for nearby BLE devices…'
      : 'Buscando dispositivos BLE cercanos…';
  String get tapScanBleMessage => isEn
      ? 'Tap "Scan BLE" to find your ESP32, Pico W or HM-10 module.'
      : 'Pulsa "Buscar BLE" para encontrar tu ESP32, Pico W o módulo HM-10.';
  String get unnamedDevice =>
      isEn ? 'Unnamed device' : 'Dispositivo sin nombre';

  // Terminal
  String get autoscroll => 'Autoscroll';
  String get hex => 'HEX';
  String get copyLogTooltip => isEn ? 'Copy log' : 'Copiar registro';
  String get logCopied => isEn
      ? 'Serial log copied to clipboard.'
      : 'Registro serial copiado al portapapeles.';
  String get clearTerminalTooltip =>
      isEn ? 'Clear terminal' : 'Limpiar terminal';
  String get noMessagesTitle =>
      isEn ? 'No messages yet.' : 'Sin mensajes todavía.';
  String get noMessagesSubtitle => isEn
      ? 'Connect your ESP32, Pico or Arduino to view the live serial monitor.'
      : 'Conecta el ESP32, Pico o Arduino para ver el monitor serial en vivo.';
  String get terminalInputHint => isEn
      ? '{"cmd":"ping"} or free text…'
      : '{"cmd":"ping"} o texto libre…';
  String get sendTooltip => isEn ? 'Send' : 'Enviar';

  // Control
  String get sectionBoardStatus => isEn ? 'Board status' : 'Estado de placa';
  String boardStatusTitle(String boardLabel) =>
      isEn ? '$boardLabel status' : 'Estado de $boardLabel';
  String get transportDisconnected => isEn ? 'Disconnected' : 'Sin conexión';
  String transportUsb(int baud) => 'USB OTG • $baud baud';
  String transportBle(int mtu, bool hasOta) =>
      'BLE • MTU $mtu${hasOta ? " • OTA" : ""}';
  String get metricChip => 'Chip';
  String get metricFirmware => 'Firmware';
  String get noResponseYet => isEn ? 'No response yet' : 'Sin respuesta aún';
  String get ping => 'Ping';
  String get enterBootsel => isEn ? 'Enter BOOTSEL' : 'Entrar a BOOTSEL';
  String get sectionGpio => isEn ? 'I/O (GPIO)' : 'Entradas / Salidas (GPIO)';
  String get onboardLed => isEn ? 'Onboard LED' : 'LED integrado';
  String relayChannel(int ch) => isEn ? 'Relay $ch' : 'Relé $ch';
  String sendsCommand(String json) => isEn ? 'Sends $json' : 'Envía $json';
  String get sectionTelemetry => isEn ? 'Telemetry' : 'Telemetría';
  String get autoTelemetryTitle =>
      isEn ? 'Automatic telemetry' : 'Telemetría automática';
  String get autoTelemetrySubtitle => isEn
      ? 'Receive continuous sensor JSON lines'
      : 'Recibir JSON de sensores continuamente';
  String get sendIntervalLabel =>
      isEn ? 'Send interval (ms):' : 'Intervalo de envío (ms):';
  String get sectionLatestReadings =>
      isEn ? 'Latest readings' : 'Últimas lecturas';

  // Charts
  String get waitingTelemetryTitle =>
      isEn ? 'Waiting for telemetry…' : 'Esperando telemetría…';
  String get waitingTelemetrySubtitle => isEn
      ? 'The board should send JSON lines with numeric fields like:'
      : 'La placa debe enviar líneas JSON con campos numéricos como:';
  String get copyCsvTooltip => isEn ? 'Copy CSV' : 'Copiar CSV';
  String get csvCopied => isEn
      ? 'Telemetry CSV copied to clipboard.'
      : 'Telemetría CSV copiada al portapapeles.';
  String get clearChartsTooltip => isEn ? 'Clear charts' : 'Limpiar gráficas';
  String get metricMin => isEn ? 'Min' : 'Mín';
  String get metricMax => isEn ? 'Max' : 'Máx';
  String get metricSamples => isEn ? 'Samples' : 'Muestras';

  // Flasher
  String get sectionProgressConsole =>
      isEn ? 'Progress & ROM console' : 'Progreso y consola ROM';
  String get flashReady => isEn ? 'Ready to flash' : 'Listo para flashear';
  String get espFlashMethodTitle =>
      isEn ? 'ESP32 flashing method' : 'Método de flasheo ESP32';
  String get usbOtgRom => 'USB OTG (ROM)';
  String get bleOta => 'BLE OTA';
  String get stepFirmwareBin =>
      isEn ? 'Firmware file (.bin)' : 'Archivo de firmware (.bin)';
  String get chooseBinOtaHint => isEn
      ? 'Choose firmware.bin (app only, NOT firmware_merged.bin).'
      : 'Elige firmware.bin (solo app, NO firmware_merged.bin).';
  String get noFileSelected =>
      isEn ? 'No file selected.' : 'Ningún archivo seleccionado.';
  String get mergedBinOtaWarning => isEn
      ? 'Do not use firmware_merged.bin for BLE OTA. Select firmware.bin '
          '(the app-only binary).'
      : 'No uses firmware_merged.bin para BLE OTA. Selecciona firmware.bin '
          '(el binario de solo aplicación).';
  String get chooseBinFile =>
      isEn ? 'Choose .bin file' : 'Elegir archivo .bin';
  String get stepEspRomOptions => isEn
      ? 'Flashing options (ESP32 ROM)'
      : 'Opciones de flasheo (ESP32 ROM)';
  String flashModeLabel(FlashMode mode) => switch (mode) {
        FlashMode.appOnly =>
          isEn ? 'App only (0x10000)' : 'Solo app (0x10000)',
        FlashMode.fullImage =>
          isEn ? 'Full image (0x0)' : 'Imagen completa (0x0)',
      };
  String flashModeDescription(FlashMode mode) => switch (mode) {
        FlashMode.appOnly => isEn
            ? 'Uses firmware.bin. Preserves the existing bootloader and partition table.'
            : 'Usa firmware.bin. Conserva el bootloader y tabla de particiones existentes.',
        FlashMode.fullImage => isEn
            ? 'Uses firmware_merged.bin. Overwrites from 0x0 (bootloader + OTA partitions + app).'
            : 'Usa firmware_merged.bin. Sobrescribe desde 0x0 (bootloader + particiones OTA + app).',
      };
  String get uploadBaudLabel =>
      isEn ? 'Upload speed:' : 'Velocidad de carga:';
  String get verifyMd5Label =>
      isEn ? 'Verify MD5 after writing' : 'Verificar MD5 después de escribir';
  String get flashEsp32 => isEn ? 'Flash ESP32' : 'Flashear ESP32';
  String get stepBleOtaStatus =>
      isEn ? 'BLE OTA status' : 'Estado de OTA por BLE';
  String otaServiceDetected(int mtu) => isEn
      ? 'OTA service detected • Negotiated MTU: $mtu bytes. Ready to send firmware.bin.'
      : 'Servicio OTA detectado • MTU negociado: $mtu bytes. Listo para enviar firmware.bin.';
  String get otaServiceMissing => isEn
      ? 'The connected BLE device does not expose the OTA service. '
          'Flash firmware_merged.bin v1.3.0+ over USB OTG first.'
      : 'El dispositivo BLE conectado no expone el servicio OTA. '
          'Flashea primero firmware_merged.bin v1.3.0+ por USB OTG.';
  String get otaConnectHint => isEn
      ? 'Connect your ESP32 from the BLE tab (top connection button). '
          'The board must run firmware v1.3.0+ with OTA partitions (min_spiffs).'
      : 'Conecta tu ESP32 desde la pestaña BLE (en el botón de conexión superior). '
          'La placa debe tener firmware v1.3.0+ con particiones OTA (min_spiffs).';
  String get sendingViaBle => isEn ? 'Sending via BLE…' : 'Enviando por BLE…';
  String get flashViaBleOta =>
      isEn ? 'Flash via BLE OTA' : 'Flashear por BLE OTA';
  String get picoBleWarning => isEn
      ? 'You are connected via BLE. You can send the Pico to BOOTSEL below, '
          'but copying the .uf2 file requires a USB OTG cable.'
      : 'Estás conectado por BLE. Puedes enviar la Pico a BOOTSEL abajo, '
          'pero copiar el archivo .uf2 requiere cable USB OTG.';
  String get stepFirmwareUf2 =>
      isEn ? 'Firmware file (.uf2)' : 'Archivo de firmware (.uf2)';
  String uf2Summary(String target, int blocks, String kb) => isEn
      ? '$target\n$blocks blocks • $kb KB'
      : '$target\n$blocks bloques • $kb KB';
  String get chooseUf2Hint => isEn
      ? 'Choose a .uf2 file (C++ or MicroPython for Pico / Pico W / Pico 2 / Pico 2 W).'
      : 'Elige un archivo .uf2 (C++ o MicroPython para Pico / Pico W / Pico 2 / Pico 2 W).';
  String get chooseUf2File =>
      isEn ? 'Choose .uf2 file' : 'Elegir archivo .uf2';
  String get stepBootselMode =>
      isEn ? 'BOOTSEL mode (RPI-RP2 / RP2350)' : 'Modo BOOTSEL (RPI-RP2 / RP2350)';
  String get rescanTooltip => isEn ? 'Detect again' : 'Volver a detectar';
  String picoBootselDetected(String chip) => isEn
      ? 'Pico detected in BOOTSEL mode ($chip).'
      : 'Pico detectada en modo BOOTSEL ($chip).';
  String get picoBootselInstructions => isEn
      ? 'Hold down the Pico BOOTSEL button while connecting it '
          'to your phone via USB OTG (or use the button below if already connected).'
      : 'Mantén presionado el botón BOOTSEL de la Pico mientras la conectas '
          'al teléfono por USB OTG (o usa el botón de abajo si ya está conectada).';
  String get sendPicoToBootsel =>
      isEn ? 'Send connected Pico to BOOTSEL' : 'Enviar Pico conectada a BOOTSEL';
  String get copyingUf2 => isEn ? 'Copying UF2…' : 'Copiando UF2…';
  String get selectDriveAndFlash => isEn
      ? 'Select RPI-RP2 / RP2350 and flash'
      : 'Seleccionar RPI-RP2 / RP2350 y flashear';
  String get arduinoBleWarning => isEn
      ? 'Flashing .hex files to Arduino Uno/Nano requires a USB OTG cable connection.'
      : 'Flashear archivos .hex en Arduino Uno/Nano requiere conexión por cable USB OTG.';
  String get stepCompiledHex =>
      isEn ? 'Compiled sketch (.hex)' : 'Sketch compilado (.hex)';
  String hexSummary(int bytes, String kb, String addrHex) => isEn
      ? 'Valid Intel HEX • $bytes bytes ($kb KB) at 0x$addrHex'
      : 'Intel HEX válido • $bytes bytes ($kb KB) en 0x$addrHex';
  String get chooseHexHint => isEn
      ? 'Choose an Intel HEX (.hex) file for Arduino Uno or Nano (ATmega328P).'
      : 'Elige un archivo Intel HEX (.hex) para Arduino Uno o Nano (ATmega328P).';
  String get chooseHexFile =>
      isEn ? 'Choose .hex file' : 'Elegir archivo .hex';
  String get stepArduinoBootloader =>
      isEn ? 'Arduino bootloader (STK500v1)' : 'Bootloader Arduino (STK500v1)';
  String arduinoProfileLabel(ArduinoFlashProfile profile) => switch (profile) {
        ArduinoFlashProfile.unoOrNanoNew =>
          isEn ? 'Uno / New Nano (115200)' : 'Uno / Nano nuevo (115200)',
        ArduinoFlashProfile.nanoOld =>
          isEn ? 'Old Nano (57600)' : 'Nano antiguo (57600)',
      };
  String get verifyFlashLabel => isEn
      ? 'Verify flash after writing'
      : 'Verificar flash después de escribir';
  String get flashArduino => isEn ? 'Flash Arduino' : 'Flashear Arduino';
  String get fileEmptyError => isEn
      ? 'The selected file is empty.'
      : 'El archivo seleccionado está vacío.';
  String fileReadError(Object error) => isEn
      ? 'Could not read file: $error'
      : 'No se pudo leer el archivo: $error';
  String get tipEspBleOta => isEn
      ? 'Tip: BLE OTA updates the app only (firmware.bin). '
          'The first time, flash firmware_merged.bin v1.3.0+ over USB OTG '
          'to install the OTA partition table.'
      : 'Consejo: la OTA por BLE actualiza solo la app (firmware.bin). '
          'La primera vez debes cargar firmware_merged.bin v1.3.0+ por USB OTG '
          'para instalar la tabla de particiones OTA.';
  String get tipEspUsbRom => isEn
      ? 'Tip: supports ESP32 / S2 / S3 / C3 / C6 over UART bridges and native '
          'USB-Serial/JTAG. If a board does not enter bootloader mode '
          'automatically, hold BOOT while tapping "Flash ESP32" and release it '
          'when ROM sync appears.'
      : 'Consejo: compatible con ESP32 / S2 / S3 / C3 / C6 por puente UART y '
          'USB-Serial/JTAG nativo. Si una placa no entra sola al bootloader, '
          'mantén presionado BOOT al pulsar "Flashear ESP32" y suéltalo cuando '
          'aparezca "Sincronizado con el ROM".';
  String get tipPico => isEn
      ? 'Tip: after copying the .uf2 file onto the RPI-RP2 or RP2350 drive, '
          'the Raspberry Pi Pico flashes and reboots automatically.'
      : 'Consejo: al copiar el .uf2 en la unidad RPI-RP2 o RP2350, '
          'la Raspberry Pi Pico graba la flash y reinicia sola.';
  String get tipArduino => isEn
      ? 'Tip: Arduino Nano clones usually use "Old Nano (57600)" '
          'while Arduino Uno / newer Nano boards use "Uno / New Nano (115200)".'
      : 'Consejo: los Arduino Nano clones suelen usar "Nano antiguo (57600)" '
          'y los Arduino Uno / Nano nuevos usan "Uno / Nano nuevo (115200)".';

  // AppState / AppController dynamic status & logs
  String get usbCableDisconnected =>
      isEn ? 'USB cable disconnected.' : 'Cable USB desconectado.';
  String boardDisconnected(String boardLabel) =>
      isEn ? '$boardLabel disconnected' : '$boardLabel desconectado';
  String get bleConnectionClosed =>
      isEn ? 'BLE connection closed.' : 'Conexión BLE cerrada.';
  String get bleDeviceDisconnected =>
      isEn ? 'BLE device disconnected' : 'Dispositivo BLE desconectado';
  String usbListError(Object e) =>
      isEn ? 'Error listing USB devices: $e' : 'Error listando USB: $e';
  String bleScanError(Object e) =>
      isEn ? 'Error scanning BLE: $e' : 'Error escaneando BLE: $e';
  String usbConnecting(String dev) =>
      isEn ? 'Connecting via USB to $dev…' : 'Conectando por USB a $dev…';
  String usbConnected(String dev) =>
      isEn ? 'Connected via USB to $dev' : 'Conectado por USB a $dev';
  String usbConnectedLog(String dev, String boardLabel, int baud) => isEn
      ? 'Connected via USB to $dev ($boardLabel) @ $baud baud.'
      : 'Conectado por USB a $dev ($boardLabel) @ $baud baud.';
  String bleConnecting(String label) =>
      isEn ? 'Connecting via BLE to $label…' : 'Conectando por BLE a $label…';
  String bleConnected(String label) =>
      isEn ? 'Connected via BLE to $label' : 'Conectado por BLE a $label';
  String bleConnectedLog(
    String label,
    String profileLabel,
    int mtu,
    bool hasOta,
  ) =>
      isEn
          ? 'Connected via BLE to $label ($profileLabel, MTU $mtu${hasOta ? ", OTA ready" : ""}).'
          : 'Conectado por BLE a $label ($profileLabel, MTU $mtu${hasOta ? ", OTA lista" : ""}).';
  String bleErrorLog(Object e) => isEn ? 'BLE error: $e' : 'Error BLE: $e';
  String get disconnectedStatus => isEn ? 'Disconnected' : 'Desconectado';
  String get disconnectedLog => isEn ? 'Disconnected.' : 'Desconectado.';
  String baudChangedLog(int baud) =>
      isEn ? 'Baud rate changed to $baud.' : 'Baud rate cambiado a $baud.';
  String sendErrorLog(Object e) =>
      isEn ? 'Send error: $e' : 'Error al enviar: $e';
  String get arduinoBleResetWarning => isEn
      ? 'Notice: Arduino over HM-10 does not support remote reset without extra wiring.'
      : 'Aviso: Arduino por HM-10 no admite reset remoto sin cableado adicional.';
  String resettingViaBle(String boardLabel) => isEn
      ? 'Resetting $boardLabel via BLE…'
      : 'Reiniciando $boardLabel por BLE…';
  String resetHint(String kind) => switch (kind) {
        'pico' => isEn ? 'JSON reset command' : 'comando JSON reset',
        'arduino' => isEn ? 'DTR pulse' : 'pulso DTR',
        _ => isEn ? 'RTS pulse' : 'pulso RTS',
      };
  String resettingBoard(String boardLabel, String hint) => isEn
      ? 'Resetting $boardLabel ($hint)…'
      : 'Reiniciando $boardLabel ($hint)…';
  String get enteringPicoBootselLog => isEn
      ? 'Sending Raspberry Pi Pico to BOOTSEL mode…'
      : 'Enviando Raspberry Pi Pico a modo BOOTSEL…';
  String get picoRebootingBootsel => isEn
      ? 'Pico rebooting into BOOTSEL mode…'
      : 'Pico reiniciando en modo BOOTSEL…';
  String get connectEspUsbFirst => isEn
      ? 'Connect the ESP32 via USB OTG first.'
      : 'Conecta primero el ESP32 por USB OTG.';
  String get flashStartingStage => isEn ? 'Starting…' : 'Iniciando…';
  String espFlashStartLog(int len, String modeLabel) => isEn
      ? 'Starting ESP32 flash ($len bytes, $modeLabel)'
      : 'Iniciando flasheo ESP32 ($len bytes, $modeLabel)';
  String get espFlashSuccessLog => isEn
      ? 'ESP32 firmware flashed and verified OK.'
      : 'Firmware ESP32 flasheado y verificado OK.';
  String get flashErrorStage => isEn ? 'Flashing error' : 'Error al flashear';
  String flashFailedLog(Object msg) =>
      isEn ? 'Flashing failed: $msg' : 'Flasheo falló: $msg';
  String get connectEspBleOtaFirst => isEn
      ? 'Connect an ESP32 with v1.3.0+ firmware (OTA enabled) via BLE.'
      : 'Conecta por BLE un ESP32 con firmware v1.3.0+ (OTA activa).';
  String get bleOtaPreparingStage =>
      isEn ? 'Preparing BLE OTA…' : 'Preparando OTA por BLE…';
  String bleOtaStartLog(int len) => isEn
      ? 'Starting BLE OTA ($len bytes)…'
      : 'Iniciando OTA por BLE ($len bytes)…';
  String get bleOtaSuccessLog => isEn
      ? 'BLE OTA completed. ESP32 rebooting.'
      : 'OTA por BLE completada. ESP32 reiniciando.';
  String get bleOtaErrorStage =>
      isEn ? 'BLE OTA error' : 'Error en OTA BLE';
  String bleOtaFailedLog(Object msg) =>
      isEn ? 'BLE OTA failed: $msg' : 'OTA BLE falló: $msg';
  String get connectArduinoUsbFirst => isEn
      ? 'Connect the Arduino via USB OTG first.'
      : 'Conecta primero el Arduino por USB OTG.';
  String get arduinoStartingStage =>
      isEn ? 'Starting STK500v1…' : 'Iniciando STK500v1…';
  String arduinoStartLog(int len, String profileLabel) => isEn
      ? 'Starting Arduino flash ($len bytes, $profileLabel)'
      : 'Iniciando flasheo Arduino ($len bytes, $profileLabel)';
  String get arduinoSuccessLog => isEn
      ? 'Arduino sketch flashed OK.'
      : 'Sketch de Arduino flasheado OK.';
  String get arduinoErrorStage =>
      isEn ? 'Error flashing Arduino' : 'Error al flashear Arduino';
  String arduinoFailedLog(Object msg) =>
      isEn ? 'Arduino flashing failed: $msg' : 'Flasheo Arduino falló: $msg';
  String get uf2ValidatingStage =>
      isEn ? 'Validating UF2 file…' : 'Validando archivo UF2…';
  String uf2ValidatingLog(String fileName, int len) => isEn
      ? 'Validating $fileName ($len bytes)…'
      : 'Validando $fileName ($len bytes)…';
  String get uf2SelectDriveStage => isEn
      ? 'Select the RPI-RP2 or RP2350 drive…'
      : 'Selecciona la unidad RPI-RP2 o RP2350…';
  String uf2ValidLog(String target, int blocks) => isEn
      ? 'Valid UF2: $target ($blocks blocks).'
      : 'UF2 válido: $target ($blocks bloques).';
  String get uf2OpeningPickerLog => isEn
      ? 'Opening Android folder picker to copy the file…'
      : 'Abriendo selector de carpeta de Android para copiar el archivo…';
  String get uf2CancelledStage =>
      isEn ? 'Cancelled by user' : 'Cancelado por el usuario';
  String get uf2CancelledLog =>
      isEn ? 'Folder selection cancelled.' : 'Selección de carpeta cancelada.';
  String uf2RebootNote(bool autoRebooted) => autoRebooted
      ? (isEn
          ? 'The Pico received the image and rebooted automatically.'
          : 'La Pico recibió la imagen y reinició automáticamente.')
      : (isEn
          ? 'File copied; the Pico will reboot automatically.'
          : 'Archivo copiado; la Pico reiniciará automáticamente.');
  String get uf2CopiedStage =>
      isEn ? 'UF2 copied to Pico!' : '¡UF2 copiado a la Pico!';
  String uf2WrittenLog(int bytesWritten, String fileName) => isEn
      ? 'Wrote $bytesWritten bytes to $fileName.'
      : 'Escritos $bytesWritten bytes en $fileName.';
  String get uf2SuccessLog => isEn
      ? 'UF2 flashed to Raspberry Pi Pico OK.'
      : 'UF2 flasheado en Raspberry Pi Pico OK.';
  String get uf2InvalidStage =>
      isEn ? 'Invalid UF2 file' : 'Archivo UF2 inválido';
  String get uf2CopyErrorFallback => isEn
      ? 'Error copying UF2 to the USB drive.'
      : 'Error al copiar UF2 a la unidad USB.';
  String get uf2ErrorStage =>
      isEn ? 'Error flashing UF2' : 'Error al flashear UF2';
  String ackLabel(String cmd, bool ok) =>
      ok ? '$cmd: OK' : (isEn ? '$cmd: failed' : '$cmd: fallo');
  String helloConnected(String chip, String fw) =>
      isEn ? 'Connected ($chip fw $fw)' : 'Conectado ($chip fw $fw)';
}
