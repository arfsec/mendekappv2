import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/schedule.dart';
import 'api_service.dart';
import 'db_service.dart';

class BleBoxDevice {
  final String address;
  final String name;
  final int rssi;
  final bool isMendekBox;

  const BleBoxDevice({
    required this.address,
    required this.name,
    required this.rssi,
    required this.isMendekBox,
  });

  factory BleBoxDevice.fromMap(Map<dynamic, dynamic> map) {
    return BleBoxDevice(
      address: (map['address'] as String?) ?? '',
      name: (map['name'] as String?) ?? 'Perangkat BLE',
      rssi: (map['rssi'] as num?)?.toInt() ?? -80,
      isMendekBox: map['isMendekBox'] == true,
    );
  }
}

class MusicBoxSyncResult {
  final bool ok;
  final String message;
  final String boxDeviceId;
  final String boxName;

  const MusicBoxSyncResult({
    required this.ok,
    required this.message,
    this.boxDeviceId = '',
    this.boxName = '',
  });
}

class MbxEncryptResult {
  final bool ok;
  final String message;
  final String outputPath;
  final String fileName;

  const MbxEncryptResult({
    required this.ok,
    required this.message,
    this.outputPath = '',
    this.fileName = '',
  });
}

class MicroSdExportItem {
  final String fileName;
  final String label;
  final int durationSec;

  const MicroSdExportItem({
    required this.fileName,
    required this.label,
    required this.durationSec,
  });
}

class MicroSdPackageResult {
  final bool ok;
  final String message;
  final String displayFolder;
  final List<MicroSdExportItem> items;
  final List<String> warnings;

  const MicroSdPackageResult({
    required this.ok,
    required this.message,
    this.displayFolder = '',
    this.items = const [],
    this.warnings = const [],
  });
}

class MusicBoxService {
  MusicBoxService._();
  static final MusicBoxService instance = MusicBoxService._();

  static const MethodChannel _channel =
      MethodChannel('com.mendekarena.mendek_arena_masteran/alarm');

  Future<bool> ensureBluetoothPermissions() async {
    final scanStatus = await Permission.bluetoothScan.request();
    final connectStatus = await Permission.bluetoothConnect.request();
    if (scanStatus.isGranted && connectStatus.isGranted) {
      return true;
    }
    // Android 11 ke bawah memakai izin lokasi untuk scan BLE
    final locStatus = await Permission.locationWhenInUse.request();
    return locStatus.isGranted ||
        (scanStatus.isGranted && connectStatus.isGranted);
  }

  Future<List<BleBoxDevice>> scanNearbyBoxes() async {
    final granted = await ensureBluetoothPermissions();
    if (!granted) {
      throw Exception(
        'Izin Bluetooth / Lokasi terdekat ditolak. Aktifkan di Pengaturan HP.',
      );
    }
    final rawList =
        await _channel.invokeMethod<List<dynamic>>('scanMusicBoxes');
    if (rawList == null) return const [];
    return rawList
        .whereType<Map<dynamic, dynamic>>()
        .map(BleBoxDevice.fromMap)
        .where((d) => d.address.isNotEmpty)
        .toList();
  }

  Future<MusicBoxSyncResult> pairAndSyncToBox(BleBoxDevice device) async {
    final session = ApiService.instance.session;
    if (session == null || session.musicBoxKey.trim().isEmpty) {
      return const MusicBoxSyncResult(
        ok: false,
        message: 'Buat 1 Key Musik Box terlebih dahulu sebelum pairing.',
      );
    }

    final schedules = await DbService.instance.getAllSchedules();
    final activeSchedules = schedules.where((s) => s.isActive).toList();
    final payload = {
      'cmd': 'SYNC_ALL',
      'box_key': session.musicBoxKey.trim().toUpperCase(),
      'expires_at': session.expiresAt ?? '',
      'epoch_sec': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'schedules': activeSchedules
          .map(
            (s) => {
              'id': s.id,
              'name': s.name,
              'is_active': s.isActive,
              'start_h': s.startHour,
              'start_m': s.startMinute,
              'end_h': s.endHour,
              'end_m': s.endMinute,
              'play_min': s.playMinutes,
              'pause_min': s.pauseMinutes,
              'start_vol': s.startVolume,
              'target_vol': s.targetVolume,
              'fade_sec': s.fadeInSeconds,
              'days': s.days,
              'tracks': s.tracks.isNotEmpty
                  ? s.tracks
                      .map((t) => '/masteran/${_safeMbxFileName(t.title)}')
                      .toList()
                  : ['/masteran/${_safeMbxFileName(s.name)}'],
            },
          )
          .toList(),
    };

    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'syncMusicBoxBle',
        {
          'address': device.address,
          'payloadJson': jsonEncode(payload),
        },
      );
      if (res == null || res['ok'] != true) {
        return MusicBoxSyncResult(
          ok: false,
          message:
              (res?['error'] as String?) ?? 'Gagal mengirim data ke Musik Box.',
        );
      }

      final boxDeviceId = ((res['boxDeviceId'] as String?) ?? '').trim();
      final boxName = ((res['boxName'] as String?) ?? device.name).trim();
      if (boxDeviceId.isEmpty) {
        return const MusicBoxSyncResult(
          ok: false,
          message: 'Musik Box tidak mengirimkan ID Chip unik.',
        );
      }

      final bindResp = await ApiService.instance.bindMusicBox(
        boxKey: session.musicBoxKey,
        boxDeviceId: boxDeviceId,
        boxName: boxName,
      );
      if (!bindResp.ok) {
        return MusicBoxSyncResult(
          ok: false,
          message: bindResp.message,
          boxDeviceId: boxDeviceId,
          boxName: boxName,
        );
      }

      return MusicBoxSyncResult(
        ok: true,
        message:
            'Berhasil dikunci & disinkron ke $boxName ($boxDeviceId). Bluetooth sekarang boleh dimatikan, data tetap tersimpan permanen di Musik Box!',
        boxDeviceId: boxDeviceId,
        boxName: boxName,
      );
    } on PlatformException catch (e) {
      return MusicBoxSyncResult(
        ok: false,
        message: e.message ?? 'Koneksi Bluetooth ke Musik Box gagal.',
      );
    } catch (e) {
      return MusicBoxSyncResult(
        ok: false,
        message: 'Terjadi kesalahan saat sync Musik Box: $e',
      );
    }
  }

  Future<MbxEncryptResult> encryptPickedAudioToMbx() async {
    final session = ApiService.instance.session;
    if (session == null ||
        session.musicBoxKey.trim().isEmpty ||
        session.musicBoxDeviceId.trim().isEmpty) {
      return const MbxEncryptResult(
        ok: false,
        message:
            'Pastikan Key Musik Box sudah dibuat dan sudah dipairing ke unit ESP32 Musik Box terlebih dahulu.',
      );
    }

    try {
      final picked =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('pickLocalMedia');
      if (picked == null) {
        return const MbxEncryptResult(
          ok: false,
          message: 'Pemilihan file audio dibatalkan.',
        );
      }
      final srcPath = (picked['path'] as String?) ?? '';
      final name = (picked['name'] as String?) ?? 'masteran.mp3';
      if (srcPath.isEmpty) {
        return const MbxEncryptResult(
          ok: false,
          message: 'Path file audio tidak ditemukan.',
        );
      }

      final outRes = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'encryptFileToMbx',
        {
          'srcPath': srcPath,
          'fileName': _safeMbxFileName(name),
          'boxKey': session.musicBoxKey.trim().toUpperCase(),
          'boxDeviceId': session.musicBoxDeviceId.trim().toUpperCase(),
        },
      );
      if (outRes == null || outRes['ok'] != true) {
        return MbxEncryptResult(
          ok: false,
          message: (outRes?['error'] as String?) ?? 'Gagal mengunci file audio.',
        );
      }

      return MbxEncryptResult(
        ok: true,
        message:
            'File berhasil dikunci ke format .mbx anti-copy! Salin ke folder /masteran/ di MicroSD Musik Box.',
        outputPath: (outRes['outputPath'] as String?) ?? '',
        fileName: (outRes['fileName'] as String?) ?? _safeMbxFileName(name),
      );
    } on PlatformException catch (e) {
      return MbxEncryptResult(
        ok: false,
        message: e.message ?? 'Gagal mengenkripsi audio ke .mbx.',
      );
    } catch (e) {
      return MbxEncryptResult(
        ok: false,
        message: 'Gagal memproses file audio: $e',
      );
    }
  }

  /// FITUR 1: Ekspor Paket Masteran Offline untuk Musik Box Bluetooth + Slot MicroSD/Flashdisk
  /// Menggabungkan playlist, terapi alam, dan jeda hening terjadwal menjadi file MP3 berurutan
  /// siap salin ke MicroSD / Flashdisk via kabel OTG HP.
  Future<MicroSdPackageResult> exportMicroSdOfflinePackage({
    required List<Schedule> schedules,
    String birdLabel = 'Masteran',
    void Function(String label, double progress)? onProgress,
  }) async {
    final activeList = schedules.where((s) => s.isActive).toList();
    final targets = activeList.isNotEmpty ? activeList : schedules;
    if (targets.isEmpty) {
      return const MicroSdPackageResult(
        ok: false,
        message: 'Belum ada jadwal masteran yang dipilih untuk diekspor.',
      );
    }

    Directory? stagingDir;
    try {
      final tempRoot = await getTemporaryDirectory();
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final folderName = '${_slugBase(birdLabel)}_$stamp';
      stagingDir = Directory('${tempRoot.path}/microsd_stage_$stamp');
      if (!stagingDir.existsSync()) {
        stagingDir.createSync(recursive: true);
      }

      final filesPayload = <Map<String, dynamic>>[];
      final items = <MicroSdExportItem>[];
      final warnings = <String>[];
      final manifest = StringBuffer()
        ..writeln('====================================================================')
        ..writeln('ANUNNAKI SF DIGITAL MASTERING — PAKET MASTERAN OFFLINE MICROSD / USB')
        ..writeln('Powered by limopancer.com')
        ..writeln('====================================================================')
        ..writeln('Profil         : $birdLabel')
        ..writeln('Waktu Ekspor   : ${now.toLocal()}')
        ..writeln('Total Jadwal   : ${targets.length}')
        ..writeln('')
        ..writeln('CARA PAKAI DI MUSIK BOX BLUETOOTH + SLOT MICROSD / FLASHDISK:')
        ..writeln('1. Hubungkan MicroSD / Flashdisk ke HP lewat kabel OTG.')
        ..writeln('2. Buka File Manager -> Download/AnunnakiSF_MicroSD/$folderName/')
        ..writeln('3. Salin seluruh isi folder tersebut ke MicroSD / Flashdisk.')
        ..writeln('4. Saat Bluetooth dimatikan, seluruh susunan masteran tetap tersimpan')
        ..writeln('   rapi dan langsung bisa diputar berurutan dari Musik Box.')
        ..writeln('')
        ..writeln('URUTAN FILE MP3:')
        ..writeln('--------------------------------------------------------------------');

      int seq = 1;
      int totalSteps = 0;
      for (final s in targets) {
        totalSteps += s.effectiveTracks.length +
            (s.ambientTherapy != 'none' ? 1 : 0) +
            (s.pauseMinutes > 0 ? 1 : 0);
      }
      int doneSteps = 0;
      void report(String msg) {
        doneSteps++;
        onProgress?.call(msg, (doneSteps / (totalSteps > 0 ? totalSteps : 1)).clamp(0.05, 0.88));
      }

      for (final s in targets) {
        manifest.writeln(
          '[JADWAL] ${s.name} (${s.timeRangeText} | Putar ${s.playMinutes}m / Jeda ${s.pauseMinutes}m | Fade ${s.startVolume}%->${s.targetVolume}%)',
        );

        final tracks = s.effectiveTracks;
        for (final t in tracks) {
          final seqStr = seq.toString().padLeft(3, '0');
          final safeTitle = _slugBase(t.title.isNotEmpty ? t.title : s.name);
          final outName = '${seqStr}_$safeTitle.mp3';
          final stageFile = File('${stagingDir.path}/$outName');
          report('Menyiapkan MP3: ${t.title}');

          final localPath = (t.localFilePath ?? s.localFilePath ?? '').trim();
          final localFile = localPath.isNotEmpty ? File(localPath) : null;
          if (localFile != null &&
              localFile.existsSync() &&
              localPath.toLowerCase().endsWith('.mp3')) {
            await localFile.copy(stageFile.path);
            filesPayload.add({
              'fileName': outName,
              'mimeType': 'audio/mpeg',
              'srcPath': stageFile.path,
            });
            items.add(MicroSdExportItem(
              fileName: outName,
              label: t.title,
              durationSec: 60,
            ));
            manifest.writeln('  $outName  — ${t.title} (File MP3 Lokal)');
          } else {
            if (t.platform == 'youtube' || t.platform == 'tiktok') {
              warnings.add(
                'Track "${t.title}" berjenis link ${t.platformLabel}: diekspor memakai audio masteran offline siap putar di MicroSD.',
              );
            }
            final assetName = _pickBirdAssetName(t.title, s.name);
            final assetBytes =
                (await rootBundle.load('assets/audio/$assetName')).buffer.asUint8List();
            // Tiled 3x (~29 detik) murni CBR tanpa klik sambungan
            final sink = stageFile.openWrite();
            for (int r = 0; r < 3; r++) {
              sink.add(assetBytes);
            }
            await sink.flush();
            await sink.close();

            filesPayload.add({
              'fileName': outName,
              'mimeType': 'audio/mpeg',
              'srcPath': stageFile.path,
            });
            items.add(MicroSdExportItem(
              fileName: outName,
              label: t.title,
              durationSec: 29,
            ));
            manifest.writeln('  $outName  — ${t.title} (~29 dtk masteran offline)');
          }
          seq++;
        }

        if (s.ambientTherapy != 'none') {
          final seqStr = seq.toString().padLeft(3, '0');
          final ambAsset = _pickAmbientAssetName(s.ambientTherapy);
          final ambLabel = s.ambientLabel.isNotEmpty ? s.ambientLabel : 'Terapi Alam';
          final outName = '${seqStr}_${_slugBase(ambLabel)}.mp3';
          report('Menyiapkan terapi alam: $ambLabel');
          final ambBytes =
              (await rootBundle.load('assets/audio/$ambAsset')).buffer.asUint8List();
          final stageFile = File('${stagingDir.path}/$outName');
          final sink = stageFile.openWrite();
          for (int r = 0; r < 3; r++) {
            sink.add(ambBytes);
          }
          await sink.flush();
          await sink.close();

          filesPayload.add({
            'fileName': outName,
            'mimeType': 'audio/mpeg',
            'srcPath': stageFile.path,
          });
          items.add(MicroSdExportItem(
            fileName: outName,
            label: ambLabel,
            durationSec: 24,
          ));
          manifest.writeln('  $outName  — Terapi Alam Penenang (~24 dtk)');
          seq++;
        }

        if (s.pauseMinutes > 0) {
          final seqStr = seq.toString().padLeft(3, '0');
          final pauseSec = s.pauseMinutes * 60;
          final outName = '${seqStr}_Jeda_Hening_${s.pauseMinutes}m.mp3';
          report('Membuat jeda hening terjadwal (${s.pauseMinutes} menit)...');
          final silBytes =
              (await rootBundle.load('assets/audio/silence_1s.mp3')).buffer.asUint8List();
          final stageFile = File('${stagingDir.path}/$outName');
          final sink = stageFile.openWrite();
          for (int i = 0; i < pauseSec; i++) {
            sink.add(silBytes);
          }
          await sink.flush();
          await sink.close();

          filesPayload.add({
            'fileName': outName,
            'mimeType': 'audio/mpeg',
            'srcPath': stageFile.path,
          });
          items.add(MicroSdExportItem(
            fileName: outName,
            label: 'Jeda Hening Terjadwal (${s.pauseMinutes} menit)',
            durationSec: pauseSec,
          ));
          manifest.writeln('  $outName  — Jeda Hening Terjadwal (${s.pauseMinutes} menit / $pauseSec dtk)');
          seq++;
        }

        manifest.writeln('');
      }

      final manifestFile = File('${stagingDir.path}/00_DAFTAR_URUTAN_MICROSD.txt');
      await manifestFile.writeAsString(manifest.toString());
      filesPayload.add({
        'fileName': '00_DAFTAR_URUTAN_MICROSD.txt',
        'mimeType': 'text/plain',
        'srcPath': manifestFile.path,
      });

      onProgress?.call('Menyimpan paket MP3 ke folder Download HP...', 0.94);
      final saveRes = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'saveMicroSdPackageFiles',
        {
          'folderName': folderName,
          'files': filesPayload,
        },
      );
      if (saveRes == null || saveRes['ok'] != true) {
        return MicroSdPackageResult(
          ok: false,
          message:
              (saveRes?['error'] as String?) ?? 'Gagal menyimpan file ke Download HP.',
        );
      }

      onProgress?.call('Selesai!', 1.0);
      final displayFolder =
          (saveRes['displayFolder'] as String?) ?? 'Download/AnunnakiSF_MicroSD/$folderName';
      return MicroSdPackageResult(
        ok: true,
        message:
            'Paket MP3 (${items.length} file berurutan + daftar urutan) berhasil disimpan di $displayFolder! Tinggal salin ke MicroSD / Flashdisk via kabel OTG.',
        displayFolder: displayFolder,
        items: items,
        warnings: warnings,
      );
    } on PlatformException catch (e) {
      return MicroSdPackageResult(
        ok: false,
        message: e.message ?? 'Gagal menyimpan paket MP3 MicroSD.',
      );
    } catch (e) {
      return MicroSdPackageResult(
        ok: false,
        message: 'Terjadi kesalahan saat ekspor MicroSD: $e',
      );
    } finally {
      try {
        if (stagingDir != null && stagingDir.existsSync()) {
          stagingDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  String _pickBirdAssetName(String title, String schedName) {
    final combo = '$title $schedName'.toLowerCase();
    if (combo.contains('kenari')) return 'synth_kenari.mp3';
    if (combo.contains('kapas')) return 'synth_kapas_tembak.mp3';
    if (combo.contains('tengkek')) return 'synth_tengkek.mp3';
    if (combo.contains('murai')) return 'synth_murai.mp3';
    return 'synth_cililin.mp3';
  }

  String _pickAmbientAssetName(String therapy) {
    switch (therapy) {
      case 'rain':
        return 'ambient_rain.mp3';
      case 'forest':
        return 'ambient_forest.mp3';
      default:
        return 'ambient_water.mp3';
    }
  }

  String _slugBase(String rawName) {
    final cleaned = rawName
        .replaceAll(RegExp(r'\.[^.]+$'), '')
        .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final base = cleaned.isEmpty ? 'Masteran' : cleaned;
    return base.length > 36 ? base.substring(0, 36) : base;
  }

  String _safeMbxFileName(String rawName) {
    final cleaned = rawName
        .replaceAll(RegExp(r'\.[^.]+$'), '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final base = cleaned.isEmpty ? 'masteran' : cleaned;
    return '$base.mbx';
  }
}
