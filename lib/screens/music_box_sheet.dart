import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/schedule.dart';
import '../services/api_service.dart';
import '../services/music_box_service.dart';

class MusicBoxSheet extends StatefulWidget {
  final Color accentColor;
  final List<Schedule> schedules;
  final String birdLabel;
  const MusicBoxSheet({
    super.key,
    required this.accentColor,
    this.schedules = const [],
    this.birdLabel = 'Masteran',
  });

  static Future<void> show(
    BuildContext context, {
    required Color accentColor,
    List<Schedule> schedules = const [],
    String birdLabel = 'Masteran',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MusicBoxSheet(
        accentColor: accentColor,
        schedules: schedules,
        birdLabel: birdLabel,
      ),
    );
  }

  @override
  State<MusicBoxSheet> createState() => _MusicBoxSheetState();
}

class _MusicBoxSheetState extends State<MusicBoxSheet> {
  int _selectedMode = 0; // 0 = MicroSD/Flashdisk (Tanpa Ubah Hardware), 1 = ESP32 Anti-Copy (.mbx)

  // State Fitur 1: Ekspor Paket Masteran Offline MicroSD / Flashdisk
  String _selectedScheduleId = 'ALL_ACTIVE';
  bool _exportingSd = false;
  double _exportProgress = 0;
  String _exportProgressLabel = '';
  MicroSdPackageResult? _sdResult;

  // State Fitur 2: Smart Musik Box ESP32 Anti-Copy
  bool _issuing = false;
  bool _scanning = false;
  bool _syncing = false;
  bool _encrypting = false;
  String? _statusText;
  bool _statusOk = true;
  List<BleBoxDevice> _devices = const [];

  Future<void> _handleExportMicroSd() async {
    final targets = _selectedScheduleId == 'ALL_ACTIVE'
        ? widget.schedules.where((s) => s.isActive).toList()
        : widget.schedules.where((s) => s.id == _selectedScheduleId).toList();
    final effective = targets.isNotEmpty
        ? targets
        : (widget.schedules.isNotEmpty ? [widget.schedules.first] : <Schedule>[]);

    setState(() {
      _exportingSd = true;
      _exportProgress = 0.05;
      _exportProgressLabel = 'Menyiapkan paket MP3 MicroSD...';
      _sdResult = null;
    });

    final res = await MusicBoxService.instance.exportMicroSdOfflinePackage(
      schedules: effective,
      birdLabel: widget.birdLabel,
      onProgress: (label, pct) {
        if (!mounted) return;
        setState(() {
          _exportProgressLabel = label;
          _exportProgress = pct;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _exportingSd = false;
      _sdResult = res;
    });
  }

  Future<void> _handleIssueKey() async {
    setState(() {
      _issuing = true;
      _statusText = null;
    });
    final res = await ApiService.instance.issueMusicBoxKey();
    if (!mounted) return;
    setState(() {
      _issuing = false;
      _statusOk = res.ok;
      _statusText = res.message;
    });
  }

  Future<void> _handleScanBle() async {
    setState(() {
      _scanning = true;
      _statusText = null;
      _devices = const [];
    });
    try {
      final list = await MusicBoxService.instance.scanNearbyBoxes();
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _devices = list;
        if (list.isEmpty) {
          _statusOk = false;
          _statusText =
              'Smart Musik Box (AnunnakiBox) tidak ditemukan. Pastikan Musik Box menyala & Bluetooth HP aktif.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _statusOk = false;
        _statusText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _handleSyncDevice(BleBoxDevice device) async {
    setState(() {
      _syncing = true;
      _statusText = null;
    });
    final res = await MusicBoxService.instance.pairAndSyncToBox(device);
    if (!mounted) return;
    setState(() {
      _syncing = false;
      _statusOk = res.ok;
      _statusText = res.message;
    });
  }

  Future<void> _handleEncryptAudio() async {
    setState(() {
      _encrypting = true;
      _statusText = null;
    });
    final res = await MusicBoxService.instance.encryptPickedAudioToMbx();
    if (!mounted) return;
    setState(() {
      _encrypting = false;
      _statusOk = res.ok;
      _statusText = res.outputPath.isNotEmpty
          ? '${res.message}\nLokasi file: ${res.outputPath}'
          : res.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ApiService.instance.session;
    final boxKey = session?.musicBoxKey ?? '';
    final boxId = session?.musicBoxDeviceId ?? '';
    final boxName = session?.musicBoxName ?? '';
    final accent = widget.accentColor;

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (_, controller) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFFF2F2F7),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFC7C7CC),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accent.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.speaker_rounded, color: accent),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Musik Box Offline (2 Mode)',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1C1C1E),
                          ),
                        ),
                        Text(
                          'MicroSD / Flashdisk OTG & ESP32 Anti-Copy • Powered by limopancer.com',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF6E6E73),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 2-Mode Switcher
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFE5E7EB),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedMode = 0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: _selectedMode == 0 ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '1. MicroSD / Flashdisk',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: _selectedMode == 0
                                      ? const Color(0xFF059669)
                                      : const Color(0xFF475569),
                                ),
                              ),
                              const Text(
                                'Tanpa ubah hardware',
                                style: TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedMode = 1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: _selectedMode == 1 ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '2. Smart Box ESP32',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: _selectedMode == 1
                                      ? accent
                                      : const Color(0xFF475569),
                                ),
                              ),
                              const Text(
                                '1 Key Anti-Copy .MBX',
                                style: TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (_selectedMode == 0) ...[
                _buildMicroSdMode(context),
              ] else ...[
                _buildEsp32Mode(context, boxKey, boxId, boxName, accent),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildMicroSdMode(BuildContext context) {
    final schedules = widget.schedules;
    final activeCount = schedules.where((s) => s.isActive).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFA7F3D0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: Color(0xFF059669),
                    child: Icon(Icons.sd_card_rounded, color: Colors.white, size: 15),
                  ),
                  SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Musik Box Bluetooth + Slot MicroSD / USB',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF065F46),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Menggabungkan daftar playlist, terapi alam, fade-in, dan jeda hening terjadwal menjadi file .MP3 berurutan (001_...mp3, 002_Jeda_Hening_Xm.mp3) untuk disalin ke MicroSD/Flashdisk via kabel OTG HP. Saat Bluetooth mati, susunan masteran tetap tersimpan rapi & langsung putar di Musik Box!',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF475569), height: 1.4),
              ),
              const SizedBox(height: 12),
              if (schedules.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Belum ada jadwal masteran. Buat jadwal masteran terlebih dahulu di beranda.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                  ),
                )
              else ...[
                const Text(
                  'Pilih Jadwal yang Akan Diekspor:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  value: _selectedScheduleId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'ALL_ACTIVE',
                      child: Text(
                        'Semua Jadwal Aktif ($activeCount jadwal)',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    ...schedules.map(
                      (s) => DropdownMenuItem(
                        value: s.id,
                        child: Text(
                          '${s.name} (${s.effectiveTracks.length} track • Jeda ${s.pauseMinutes}m)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                  ],
                  onChanged: _exportingSd
                      ? null
                      : (v) {
                          if (v != null) setState(() => _selectedScheduleId = v);
                        },
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _exportingSd ? null : _handleExportMicroSd,
                  icon: _exportingSd
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_for_offline_rounded, size: 19),
                  label: Text(
                    _exportingSd
                        ? 'Menyusun Paket MP3...'
                        : 'Ekspor Paket Masteran Offline (.MP3)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
              if (_exportingSd) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: _exportProgress,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                  color: const Color(0xFF059669),
                  backgroundColor: const Color(0xFFE2E8F0),
                ),
                const SizedBox(height: 6),
                Text(
                  _exportProgressLabel,
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                ),
              ],
            ],
          ),
        ),
        if (_sdResult != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _sdResult!.ok ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _sdResult!.ok ? const Color(0xFF6EE7B7) : const Color(0xFFFCA5A5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _sdResult!.message,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _sdResult!.ok
                        ? const Color(0xFF065F46)
                        : const Color(0xFF991B1B),
                  ),
                ),
                if (_sdResult!.items.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Urutan File MP3 Tersimpan:',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  for (final it in _sdResult!.items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              it.fileName,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                                color: Color(0xFF1E293B),
                              ),
                            ),
                          ),
                          Text(
                            '${it.durationSec} dtk',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (_sdResult!.warnings.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    _sdResult!.warnings.first,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF92400E)),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Panduan Salin ke MicroSD / Flashdisk (OTG):',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 6),
              Text(
                '1. Tancapkan Card Reader MicroSD atau Flashdisk ke HP lewat kabel OTG.\n'
                '2. Buka aplikasi "Files / File Saya" -> Unduhan (Download) -> AnunnakiSF_MicroSD.\n'
                '3. Salin semua file .mp3 ke MicroSD/USB lalu colok ke Musik Box Bluetooth Anda.',
                style: TextStyle(fontSize: 12, color: Color(0xFF475569), height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEsp32Mode(
    BuildContext context,
    String boxKey,
    String boxId,
    String boxName,
    Color accent,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_statusText != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: _statusOk ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _statusOk ? const Color(0xFF6EE7B7) : const Color(0xFFFCA5A5),
              ),
            ),
            child: Text(
              _statusText!,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: _statusOk ? const Color(0xFF065F46) : const Color(0xFF991B1B),
              ),
            ),
          ),
        ],

        _StepCard(
          step: '1',
          title: 'Buat 1 Key Musik Box (ESP32 Anti-Copy)',
          subtitle: boxKey.isEmpty
              ? 'Kuota: 0 / 1 terpakai. Setiap penyewa berhak membuat tepat 1 Key untuk mengunci 1 unit Musik Box.'
              : 'Kuota: 1 / 1 terpakai. Key ini terkunci khusus untuk akun sewa Anda.',
          accent: accent,
          child: boxKey.isEmpty
              ? FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    minimumSize: const Size(double.infinity, 46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _issuing ? null : _handleIssueKey,
                  icon: _issuing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.vpn_key_rounded, size: 18),
                  label: Text(
                    _issuing ? 'Membuat Key...' : 'Buat 1 Key Musik Box',
                  ),
                )
              : Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          boxKey,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Salin Key',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: boxKey));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Key Musik Box disalin.'),
                            ),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 12),

        _StepCard(
          step: '2',
          title: 'Kirim Jadwal via Bluetooth (Tahan BLE OFF)',
          subtitle: boxId.isNotEmpty
              ? 'Terkunci ke $boxName ($boxId). Setelah sinkron, Bluetooth HP boleh dimatikan dan jadwal tetap tersimpan di Musik Box!'
              : 'Scan perangkat AnunnakiBox via Bluetooth BLE untuk mengunci Key & menyalin seluruh jadwal aktif ke memori Musik Box.',
          accent: accent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: accent.withOpacity(0.12),
                  foregroundColor: accent,
                  minimumSize: const Size(double.infinity, 46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: boxKey.isEmpty || _scanning || _syncing
                    ? null
                    : _handleScanBle,
                icon: _scanning
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: accent,
                        ),
                      )
                    : const Icon(Icons.bluetooth_searching_rounded, size: 18),
                label: Text(
                  _scanning
                      ? 'Mencari Musik Box (3.5d)...'
                      : 'Scan & Kirim Jadwal ke Musik Box',
                ),
              ),
              if (_devices.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final d in _devices)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: d.isMendekBox
                            ? accent.withOpacity(0.5)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.speaker_rounded,
                        color: d.isMendekBox ? accent : const Color(0xFF64748B),
                      ),
                      title: Text(
                        d.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: Text(
                        '${d.address} • Sinyal ${d.rssi} dBm',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: _syncing ? null : () => _handleSyncDevice(d),
                        child: Text(_syncing ? 'Sync...' : 'Kunci & Sync'),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        _StepCard(
          step: '3',
          title: 'Kunci File Audio ke .MBX Anti-Copy',
          subtitle:
              'Mengubah MP3/WAV menjadi format .mbx terenkripsi khusus untuk ID Musik Box ESP32 Anda agar tidak bisa dicopy/diputar di perangkat lain.',
          accent: accent,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0F172A),
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: (boxKey.isEmpty || boxId.isEmpty || _encrypting)
                ? null
                : _handleEncryptAudio,
            icon: _encrypting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.lock_rounded, size: 18),
            label: Text(
              _encrypting
                  ? 'Mengunci File Audio...'
                  : 'Pilih Audio & Kunci Jadi .MBX',
            ),
          ),
        ),
      ],
    );
  }
}

class _StepCard extends StatelessWidget {
  final String step;
  final String title;
  final String subtitle;
  final Color accent;
  final Widget child;

  const _StepCard({
    required this.step,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: accent,
                child: Text(
                  step,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1C1C1E),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF6E6E73),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
