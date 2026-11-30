import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tangoinnos_ota/ble/ble_models.dart';
import 'package:tangoinnos_ota/ble/host_ota_service.dart';
import 'package:tangoinnos_ota/core/crc32.dart';
import 'package:tangoinnos_ota/core/dfu_package.dart';
import 'package:tangoinnos_ota/core/host_firmware.dart';
import 'package:tangoinnos_ota/core/iap_repair.dart';

void main() {
  test('HostFirmware slices bundled AB73.12 and AB31 full-chip images with exact CRC32', () {
    final ab73Raw = File('assets/firmware/FIRE4000-V0.3.6.5-AB73.12.bin').readAsBytesSync();
    expect(Crc32.hex(Crc32.compute(ab73Raw)), 'ADEB1931');
    final ab73 = HostFirmware.fromBytes(ab73Raw, 'AB73.12');
    expect(ab73.base, 0x1000);
    expect(ab73.end, 0x3C000);
    expect(ab73.size, 241664);
    expect(ab73.crc32Hex, 'A4B1DA3E');
    expect(ab73.isInAppRegion, isTrue);

    final ab31Raw = File('assets/firmware/FIRE4000-Original-AB31.bin').readAsBytesSync();
    expect(Crc32.hex(Crc32.compute(ab31Raw)), '7C81BAA0');
    final ab31 = HostFirmware.fromBytes(ab31Raw, 'AB31');
    expect(ab31.crc32Hex, 'AA209F9F');
  });

  test('IapRepair inspects and repairs full-chip image using bundled iap_new.bin', () {
    final fullRaw = File('assets/firmware/FIRE4000-V0.3.6.5-AB73.12.bin').readAsBytesSync();
    final iapNew = File('assets/firmware/iap_new.bin').readAsBytesSync();
    expect(iapNew.length, IapRepair.iapSize);

    final info = IapRepair.inspect(fullRaw);
    expect(info.fullChip, isTrue);
    expect(info.appBytes, 241664);

    final repaired = IapRepair.repair(fullRaw, iapNew);
    final repairedInfo = IapRepair.inspect(repaired);
    expect(repairedInfo.fullChip, isTrue);
    expect(repairedInfo.oldIap, isFalse);
    expect(repairedInfo.entry, '6F 00 00 7C');
    expect(repairedInfo.iapState, contains('New IAP'));
  });

  test('HostFirmware and IapRepair recognize both JumpIAP signatures and v2.0.4/compat/old IAP entries', () {
    Uint8List buildSyntheticFullChip(List<int> jumpSig, List<int> iapEntry) {
      final img = Uint8List(0x40000);
      img.setRange(0, 4, jumpSig);
      // Dummy APP payload at 0x1000
      img.setRange(0x1000, 0x1008, [0x6F, 0x10, 0x10, 0x2E, 0x01, 0x00, 0x00, 0x00]);
      img.setRange(0x3C000, 0x3C004, iapEntry);
      return img;
    }

    // Legacy JumpIAP + v2.0.4 IAP (6F 00 00 7C)
    final legacyNew = buildSyntheticFullChip([0x6F, 0xC0, 0x03, 0x00], [0x6F, 0x00, 0x00, 0x7C]);
    expect(HostFirmware.isFullChipImage(legacyNew), isTrue);
    final fwLegacyNew = HostFirmware.fromBytes(legacyNew, 'legacy_new.bin');
    expect(fwLegacyNew.iapWarning, isFalse);
    expect(fwLegacyNew.iapNote, contains('new IAP'));
    final infoLegacyNew = IapRepair.inspect(legacyNew);
    expect(infoLegacyNew.fullChip, isTrue);
    expect(infoLegacyNew.oldIap, isFalse);
    expect(infoLegacyNew.entry, '6F 00 00 7C');

    // Neon JumpIAP (B7 12 00 40) + v2.0.4 IAP (6F 00 00 7C)
    final neonNew = buildSyntheticFullChip([0xB7, 0x12, 0x00, 0x40], [0x6F, 0x00, 0x00, 0x7C]);
    expect(HostFirmware.isFullChipImage(neonNew), isTrue);
    final fwNeonNew = HostFirmware.fromBytes(neonNew, 'neon_new.bin');
    expect(fwNeonNew.iapWarning, isFalse);
    expect(fwNeonNew.iapNote, contains('new IAP'));
    final infoNeonNew = IapRepair.inspect(neonNew);
    expect(infoNeonNew.fullChip, isTrue);
    expect(infoNeonNew.oldIap, isFalse);
    expect(infoNeonNew.entry, '6F 00 00 7C');

    // Neon JumpIAP (B7 12 00 40) + compat 2026-11 IAP (6F 00 40 7B)
    final neonCompat = buildSyntheticFullChip([0xB7, 0x12, 0x00, 0x40], [0x6F, 0x00, 0x40, 0x7B]);
    final fwNeonCompat = HostFirmware.fromBytes(neonCompat, 'neon_compat.bin');
    expect(fwNeonCompat.iapWarning, isFalse);
    expect(fwNeonCompat.iapNote, contains('new IAP'));
    final infoNeonCompat = IapRepair.inspect(neonCompat);
    expect(infoNeonCompat.fullChip, isTrue);
    expect(infoNeonCompat.oldIap, isFalse);
    expect(infoNeonCompat.entry, '6F 00 40 7B');

    // Neon JumpIAP (B7 12 00 40) + old 2024 IAP (6F 00 C0 76) -> warns & repairs cleanly
    final neonOld = buildSyntheticFullChip([0xB7, 0x12, 0x00, 0x40], [0x6F, 0x00, 0xC0, 0x76]);
    final fwNeonOld = HostFirmware.fromBytes(neonOld, 'neon_old.bin');
    expect(fwNeonOld.iapWarning, isTrue);
    expect(fwNeonOld.iapNote, contains('old 2024 IAP'));
    final infoNeonOld = IapRepair.inspect(neonOld);
    expect(infoNeonOld.fullChip, isTrue);
    expect(infoNeonOld.oldIap, isTrue);
    expect(infoNeonOld.entry, '6F 00 C0 76');

    final iapNew = File('assets/firmware/iap_new.bin').readAsBytesSync();
    final repairedNeon = IapRepair.repair(neonOld, iapNew);
    final repairedNeonInfo = IapRepair.inspect(repairedNeon);
    expect(repairedNeonInfo.fullChip, isTrue);
    expect(repairedNeonInfo.oldIap, isFalse);
    expect(repairedNeonInfo.entry, '6F 00 00 7C');
  });

  test('BleUuids.classify prioritizes OTAOTA name and 0xFEE0 service UUID over DFU/APP', () {
    expect(BleUuids.classify('OTAOTA_OTAOTA_OTA', const []), DeviceKind.ota);
    expect(BleUuids.classify('FIRE4000-Tango', [BleUuids.svcOta]), DeviceKind.ota);
    expect(BleUuids.classify('', [Guid('fee0')]), DeviceKind.ota);
    expect(BleUuids.classify('NVISTI-DFU', [BleUuids.svcOta]), DeviceKind.ota);
    expect(BleUuids.classify('NVISTI-DFU', const []), DeviceKind.dfu);
    expect(BleUuids.classify('', [Guid('fe59')]), DeviceKind.dfu);
    expect(BleUuids.classify('FIRE4000-Tango', [BleUuids.svcApp]), DeviceKind.app);
  });

  test('DfuPackage parses bundled ABBM 73.20 zip with exact CRC32', () {
    final zipRaw = File('assets/firmware/ABBM-BLE-FIRE4000-v73.20.zip').readAsBytesSync();
    final pkg = DfuPackage.fromZipBytes(zipRaw, 'ABBM-BLE-FIRE4000-v73.20.zip');
    expect(pkg.bin.length, 137844);
    expect(pkg.dat.length, 145);
    expect(pkg.crcBinHex, '6444A509');
    expect(pkg.crcDatHex, '9050A106');
  });

  test('HostOtaService.parseDeviceInfo parses CH582 20-byte 0x84 reply accurately', () {
    final reply = [
      0x02, 0x00, 0xC0, 0x03, 0x00, 0x00, 0x10, 0x83, 0x00, 0x7F,
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    ];
    final info = HostOtaService.parseDeviceInfo(reply);
    expect(info.limit, 0x3C000);
    expect(info.blockSize, 4096);
    expect(info.chipId, 0x0083);
  });

  test('HostOtaService.buildErasePacket builds exact 6-byte CH582 0x81 packets', () {
    expect(
      HostOtaService.buildErasePacket(0x1000, 2),
      equals([0x81, 0x04, 0x00, 0x01, 0x02, 0x00]),
    );
    expect(
      HostOtaService.buildErasePacket(0x39000, 2),
      equals([0x81, 0x04, 0x00, 0x39, 0x02, 0x00]),
    );
  });

  test('HostOtaService.planEraseBatches splits 58 blocks across 2-block and 4-block batches', () {
    final iosBatches = HostOtaService.planEraseBatches(
      0x1000,
      58,
      blockSize: 4096,
      maxBlocksPerBatch: 2,
    );
    expect(iosBatches.length, 29);
    expect(iosBatches.first, (start: 0x1000, blocks: 2));
    expect(iosBatches.last, (start: 0x39000, blocks: 2));
    expect(iosBatches.fold<int>(0, (sum, b) => sum + b.blocks), 58);

    final androidBatches = HostOtaService.planEraseBatches(
      0x1000,
      58,
      blockSize: 4096,
      maxBlocksPerBatch: 4,
    );
    expect(androidBatches.length, 15);
    expect(androidBatches.first, (start: 0x1000, blocks: 4));
    expect(androidBatches.last, (start: 0x39000, blocks: 2));
    expect(androidBatches.fold<int>(0, (sum, b) => sum + b.blocks), 58);
  });
}
