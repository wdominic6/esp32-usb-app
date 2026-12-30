/// Chip metadata and ROM bootloader quirks for the Espressif ESP32 family,
/// matching upstream `espressif/esptool` target definitions.
class EspChipInfo {
  const EspChipInfo({
    required this.name,
    required this.imageChipId,
    required this.bootloaderOffset,
    this.magicValue,
    required this.flashDeflBeginHasEncryptArg,
    this.disableWatchdogsOnUsbJtag = false,
    this.rtcWdtProtectReg,
    this.rtcWdtConfig0Reg,
    this.rtcSwdProtectReg,
    this.rtcSwdConfReg,
  });

  final String name;
  final int imageChipId;
  final int bootloaderOffset;
  final int? magicValue;

  /// On ESP32-S2/S3/C3/C6/C2/H2, ROM `--no-stub` `FLASH_DEFL_BEGIN` expects
  /// a 5th uint32 (`encrypt = 0`, 20 bytes total). Classic ESP32 expects only
  /// 4 uint32s (16 bytes total).
  final bool flashDeflBeginHasEncryptArg;

  /// When connected via internal USB-Serial/JTAG, RTC WDT and SWD watchdogs
  /// are not reset automatically on ESP32-S3 and ESP32-C3 and can reboot the
  /// board mid-flash unless disabled/auto-fed first.
  final bool disableWatchdogsOnUsbJtag;
  final int? rtcWdtProtectReg;
  final int? rtcWdtConfig0Reg;
  final int? rtcSwdProtectReg;
  final int? rtcSwdConfReg;

  static const int rtcWdtWkey = 0x50D83AA1;
  static const int rtcSwdWkey = 0x8F1D312A;
  static const int rtcSwdAutoFeedEn = 0x80000000; // 1 << 31

  static const EspChipInfo esp32 = EspChipInfo(
    name: 'ESP32',
    imageChipId: 0,
    bootloaderOffset: 0x1000,
    magicValue: 0x00F01D83,
    flashDeflBeginHasEncryptArg: false,
  );

  static const EspChipInfo esp32s2 = EspChipInfo(
    name: 'ESP32-S2',
    imageChipId: 2,
    bootloaderOffset: 0x1000,
    magicValue: 0x000007C6,
    flashDeflBeginHasEncryptArg: true,
  );

  static const EspChipInfo esp32c3 = EspChipInfo(
    name: 'ESP32-C3',
    imageChipId: 5,
    bootloaderOffset: 0x0,
    flashDeflBeginHasEncryptArg: true,
    disableWatchdogsOnUsbJtag: true,
    rtcWdtProtectReg: 0x600080A8,
    rtcWdtConfig0Reg: 0x60008090,
    rtcSwdProtectReg: 0x600080B0,
    rtcSwdConfReg: 0x600080AC,
  );

  static const EspChipInfo esp32s3 = EspChipInfo(
    name: 'ESP32-S3',
    imageChipId: 9,
    bootloaderOffset: 0x0,
    flashDeflBeginHasEncryptArg: true,
    disableWatchdogsOnUsbJtag: true,
    rtcWdtProtectReg: 0x600080B0,
    rtcWdtConfig0Reg: 0x60008098,
    rtcSwdProtectReg: 0x600080B8,
    rtcSwdConfReg: 0x600080B4,
  );

  static const EspChipInfo esp32c2 = EspChipInfo(
    name: 'ESP32-C2',
    imageChipId: 12,
    bootloaderOffset: 0x0,
    flashDeflBeginHasEncryptArg: true,
  );

  static const EspChipInfo esp32c6 = EspChipInfo(
    name: 'ESP32-C6',
    imageChipId: 13,
    bootloaderOffset: 0x0,
    flashDeflBeginHasEncryptArg: true,
  );

  static const EspChipInfo esp32h2 = EspChipInfo(
    name: 'ESP32-H2',
    imageChipId: 16,
    bootloaderOffset: 0x0,
    flashDeflBeginHasEncryptArg: true,
  );

  static const List<EspChipInfo> all = [
    esp32,
    esp32s2,
    esp32c3,
    esp32s3,
    esp32c2,
    esp32c6,
    esp32h2,
  ];

  static EspChipInfo? fromChipId(int chipId) {
    for (final info in all) {
      if (info.imageChipId == chipId) return info;
    }
    return null;
  }

  static EspChipInfo? fromMagicValue(int magic) {
    for (final info in all) {
      if (info.magicValue == magic) return info;
    }
    return null;
  }
}

/// Result of querying the target ESP ROM via `GET_SECURITY_INFO` or fallback
/// `READ_REG(0x40001000)`.
class EspChipDetection {
  const EspChipDetection({
    this.chip,
    this.chipId,
    this.magicValue,
  });

  final EspChipInfo? chip;
  final int? chipId;
  final int? magicValue;

  String get displayName {
    if (chip != null) return chip!.name;
    if (chipId != null) return 'ESP32 (ID $chipId)';
    final hex = (magicValue ?? 0).toRadixString(16).padLeft(8, '0');
    return 'ESP32 (0x$hex)';
  }

  String get identifierLabel {
    if (chipId != null) return 'ID $chipId';
    final hex = (magicValue ?? 0).toRadixString(16).padLeft(8, '0');
    return '0x$hex';
  }

  /// Unknown chips that answer `GET_SECURITY_INFO` with a `chipId` are newer
  /// Espressif targets, which expect the 20-byte `FLASH_DEFL_BEGIN` format.
  bool get flashDeflBeginHasEncryptArg =>
      chip?.flashDeflBeginHasEncryptArg ?? (chipId != null);
}
