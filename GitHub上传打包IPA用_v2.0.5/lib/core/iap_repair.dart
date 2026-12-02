import 'dart:typed_data';
import 'crc32.dart';
import 'host_firmware.dart';

class IapInspectInfo {
  final bool fullChip;
  final String iapState;
  final bool oldIap;
  final String entry;
  final int appCrc;
  final int appBytes;

  const IapInspectInfo({
    required this.fullChip,
    required this.iapState,
    required this.oldIap,
    required this.entry,
    required this.appCrc,
    required this.appBytes,
  });

  String get appCrcHex => Crc32.hex(appCrc);
}

class IapRepair {
  static const int iapOff = 0x3C000;
  static const int iapSize = 0x4000; // 16,384 bytes

  static bool isFullChip(Uint8List raw) {
    if (raw.length < iapOff + 4) return false;
    return HostFirmware.hasJumpIapSignature(raw);
  }

  static IapInspectInfo inspect(Uint8List raw) {
    if (!isFullChip(raw)) {
      return IapInspectInfo(
        fullChip: false,
        iapState: 'Not a full-chip image (APP only, no IAP involved)',
        oldIap: false,
        entry: '--',
        appCrc: Crc32.compute(raw),
        appBytes: raw.length,
      );
    }

    final e = raw.sublist(iapOff, iapOff + 4);
    final entryStr =
        e.map((b) => b.toRadixString(16).toUpperCase().padLeft(2, '0')).join(' ');
    final appSlice = Uint8List.sublistView(raw, HostFirmware.appStart, iapOff);
    final appCrc = Crc32.compute(appSlice);

    final isNew = HostFirmware.isNewIapEntry(e);
    final isOld = HostFirmware.isOldIapEntry(e);

    if (isNew) {
      return IapInspectInfo(
        fullChip: true,
        iapState: 'New IAP (matches this APP ✓)',
        oldIap: false,
        entry: entryStr,
        appCrc: appCrc,
        appBytes: appSlice.length,
      );
    }
    if (isOld) {
      return IapInspectInfo(
        fullChip: true,
        iapState: 'Old 2024 IAP (blocks device from entering OTA ✗)',
        oldIap: true,
        entry: entryStr,
        appCrc: appCrc,
        appBytes: appSlice.length,
      );
    }
    return IapInspectInfo(
      fullChip: true,
      iapState: 'Unknown IAP (recommended to replace)',
      oldIap: false,
      entry: entryStr,
      appCrc: appCrc,
      appBytes: appSlice.length,
    );
  }

  /// Replaces 0x3C000..0x40000 in [raw] with [newIapBin] (assets/firmware/iap_new.bin).
  static Uint8List repair(Uint8List raw, Uint8List newIapBin) {
    if (!isFullChip(raw)) {
      throw const FormatException('Not a full-chip image (no JumpIAP at 0x0); no IAP swap needed');
    }
    if (raw.length < iapOff + iapSize) {
      throw const FormatException('Full-chip image is shorter than 0x40000 bytes');
    }
    if (newIapBin.length != iapSize) {
      throw FormatException('Bundled iap_new.bin has unexpected size (${newIapBin.length} B)');
    }
    final out = Uint8List.fromList(raw);
    out.setRange(iapOff, iapOff + iapSize, newIapBin);
    return out;
  }
}
