import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/toko_state.dart';
import '../../services/toko_api_service.dart';
import '../../theme/app_colors.dart';
import '../../widgets/app_image.dart';
import '../../widgets/toko_ai_cs_sheet.dart';
import '../auth/store_map_picker_dialog.dart';
import 'edit_profile_screen.dart';

class TokoProfileScreen extends StatefulWidget {
  final VoidCallback? onLogout;

  const TokoProfileScreen({super.key, this.onLogout});

  @override
  State<TokoProfileScreen> createState() => _TokoProfileScreenState();
}

class _TokoProfileScreenState extends State<TokoProfileScreen> {
  void _openEditProfileSheet() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(
          initialName: TokoState.ownerName.value,
          initialStoreName: TokoState.storeName.value,
          initialAvatar: TokoState.ownerAvatar.value,
          initialBanner: TokoState.storeBanner.value,
        ),
      ),
    );

    if (result != null && result is Map<String, dynamic> && mounted) {
      if (result['name'] != null) {
        TokoState.ownerName.value = result['name'] as String;
      }
      if (result['storeName'] != null) {
        TokoState.storeName.value = result['storeName'] as String;
      }
      if (result['photoPath'] != null) {
        TokoState.ownerAvatar.value = result['photoPath'] as String;
      }
      if (result['bannerUrl'] != null) {
        TokoState.storeBanner.value = result['bannerUrl'] as String;
      }
    }
  }

  void _openOperationalHoursSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _OperationalHoursSheet(
        days: TokoState.operationalDays.value,
        openHour: TokoState.openHour.value,
        closeHour: TokoState.closeHour.value,
        onSave: (d, o, c, autoSyncNow) async {
          TokoState.operationalDays.value = d;
          TokoState.openHour.value = o;
          TokoState.closeHour.value = c;
          final api = TokoApiService();
          final sid = TokoState.storeId;
          if (api.hasSession && sid != null && sid.isNotEmpty) {
            try {
              await api.updateStoreHours(sid, openTime: o, closeTime: c);
              if (autoSyncNow != null && TokoState.userStatus.value == 'ACTIVE') {
                TokoState.isStoreOpen.value = autoSyncNow;
                await api.setStoreOpenStatus(sid, autoSyncNow);
              }
            } catch (_) {}
          }
        },
      ),
    );
  }

  void _openLocationSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _LocationSheet(
        address: TokoState.storeAddress.value,
        postal: TokoState.storePostal.value,
        country: TokoState.storeCountry.value,
        lat: TokoState.storeLat.value,
        lng: TokoState.storeLng.value,
        onSave: (newAddr, newPostal, newCountry, newLat, newLng) async {
          TokoState.storeAddress.value = newAddr;
          TokoState.storePostal.value = newPostal;
          TokoState.storeCountry.value = newCountry;
          TokoState.storeLat.value = newLat;
          TokoState.storeLng.value = newLng;
          final api = TokoApiService();
          final sid = TokoState.storeId;
          if (api.hasSession && sid != null && sid.isNotEmpty) {
            try {
              await api.updateStoreLocation(
                sid,
                address: newAddr,
                lat: newLat,
                lng: newLng,
              );
            } catch (_) {}
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // ponytail: profile settings combined in one screen; upgrade to nested sub-routes when account settings expand
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([
            TokoState.userStatus,
            TokoState.isStoreOpen,
            TokoState.storeName,
            TokoState.ownerName,
            TokoState.storeCategory,
            TokoState.operationalDays,
            TokoState.openHour,
            TokoState.closeHour,
            TokoState.storeAddress,
            TokoState.storePostal,
            TokoState.storeCountry,
            TokoState.ownerAvatar,
          ]),
          builder: (context, _) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Profil Toko',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () => showTokoAiCsSheet(context),
                        child: const Text(
                          'Bantuan',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _buildStoreHeroCard(),
                  const SizedBox(height: 16),
                  _buildAutoAcceptCard(),
                  const SizedBox(height: 16),
                  _buildSettingsListCard(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildStoreHeroCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.borderLight),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          GestureDetector(
            onTap: _openEditProfileSheet,
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.primaryLight, width: 2),
              ),
              child: AppImage(
                assetPath: TokoState.ownerAvatar.value,
                width: 80,
                height: 80,
                borderRadius: const BorderRadius.all(Radius.circular(40)),
                fit: BoxFit.cover,
                placeholder: DecoratedBox(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.primary,
                  ),
                  child: Center(
                    child: Builder(
                      builder: (_) {
                        final parts = TokoState.storeName.value
                            .trim()
                            .split(RegExp(r'\s+'))
                            .where((p) => p.isNotEmpty)
                            .toList();
                        final ini = parts.length > 1
                            ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
                            : (parts.isNotEmpty ? parts[0][0].toUpperCase() : 'T');
                        return Text(
                          ini,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            TokoState.storeName.value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${TokoState.storeCategory.value} • ${TokoState.ownerName.value}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: TokoState.isStoreOpen.value ? AppColors.primarySoft : const Color(0xFFFEE2E2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              TokoState.isStoreOpen.value ? 'BUKA' : 'TUTUP',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: TokoState.isStoreOpen.value ? AppColors.primary : AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAutoAcceptCard() {
    final isPending = TokoState.userStatus.value != 'ACTIVE';
    final isOpen = !isPending && TokoState.isStoreOpen.value;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: const Icon(Icons.storefront_rounded, color: AppColors.primary, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Toko Buka / Tutup',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isPending
                      ? 'Dikunci sementara menunggu verifikasi Admin'
                      : (isOpen ? 'Toko aktif menerima pesanan masuk' : 'Toko tutup sementara, pesanan dijeda'),
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: isOpen,
            onChanged: isPending
                ? null
                : (val) async {
                    final prev = TokoState.isStoreOpen.value;
                    TokoState.isStoreOpen.value = val;
                    final api = TokoApiService();
                    final sid = TokoState.storeId;
                    if (api.hasSession && sid != null && sid.isNotEmpty) {
                      try {
                        await api.setStoreOpenStatus(sid, val);
                      } catch (e) {
                        TokoState.isStoreOpen.value = prev;
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Gagal mengubah status: $e'), backgroundColor: AppColors.danger),
                          );
                        }
                      }
                    }
                  },
            activeThumbColor: AppColors.primary,
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsListCard() {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _settingItem(
            icon: Icons.edit_outlined,
            title: 'Edit Profil Toko',
            onTap: _openEditProfileSheet,
          ),
          const Divider(height: 1, color: AppColors.borderLight),
          _settingItem(
            icon: Icons.access_time_rounded,
            title: 'Jam Operasional',
            subtitle: '${TokoState.operationalDays.value} ${TokoState.openHour.value} - ${TokoState.closeHour.value}',
            onTap: _openOperationalHoursSheet,
          ),
          const Divider(height: 1, color: AppColors.borderLight),
          _settingItem(
            icon: Icons.location_on_outlined,
            title: 'Pengaturan Lokasi',
            onTap: _openLocationSheet,
          ),
          const Divider(height: 1, color: AppColors.borderLight),
          _settingItem(
            icon: Icons.cancel_outlined,
            title: 'Keluar Akun',
            titleColor: AppColors.danger,
            onTap: () {
              showDialog(
                context: context,
                builder: (ctx) => Dialog(
                  backgroundColor: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 20,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Apakah Anda Yakin',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppColors.dark,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 90,
                              height: 38,
                              child: ElevatedButton(
                                onPressed: () async {
                                  Navigator.pop(ctx);
                                  if (widget.onLogout != null) {
                                    widget.onLogout!();
                                  } else {
                                    await TokoApiService().logout();
                                    TokoState.clearForLogout();
                                  }
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF22C55E),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text('Iya', style: TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                            const SizedBox(width: 14),
                            SizedBox(
                              width: 90,
                              height: 38,
                              child: ElevatedButton(
                                onPressed: () => Navigator.pop(ctx),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFEF4444),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text('Tidak', style: TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _settingItem({
    required IconData icon,
    required String title,
    String? subtitle,
    Color? titleColor,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: titleColor ?? AppColors.textPrimary, size: 22),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: titleColor ?? AppColors.textPrimary,
        ),
      ),
      subtitle: subtitle != null
          ? Text(subtitle, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary))
          : null,
      trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted, size: 22),
    );
  }
}

class _OperationalHoursSheet extends StatefulWidget {
  final String days;
  final String openHour;
  final String closeHour;
  final Function(String days, String openHour, String closeHour, bool? autoSyncOpen) onSave;

  const _OperationalHoursSheet({
    required this.days,
    required this.openHour,
    required this.closeHour,
    required this.onSave,
  });

  @override
  State<_OperationalHoursSheet> createState() => _OperationalHoursSheetState();
}

class _OperationalHoursSheetState extends State<_OperationalHoursSheet> {
  static const List<String> _dayPresets = [
    'Senin - Minggu',
    'Senin - Jumat',
    'Senin - Sabtu',
    'Sabtu - Minggu',
  ];
  static const List<String> _indonesianWeekdays = [
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  late TextEditingController _daysController;
  late TextEditingController _openController;
  late TextEditingController _closeController;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  bool _autoSyncRealtime = true;
  bool _usePerDaySchedule = false;
  late List<Map<String, dynamic>> _dailySchedules;

  static const _schedulePrefsKey = 'toko_daily_schedules_v1';

  @override
  void initState() {
    super.initState();
    _daysController = TextEditingController(text: widget.days);
    _openController = TextEditingController(text: widget.openHour);
    _closeController = TextEditingController(text: widget.closeHour);
    _dailySchedules = _indonesianWeekdays
        .map((d) => <String, dynamic>{
              'day': d,
              'enabled': true,
              'open': widget.openHour,
              'close': widget.closeHour,
            })
        .toList();
    unawaited(_loadPerDaySchedule());
    _clockTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  Future<void> _loadPerDaySchedule() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_schedulePrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final enabledFlag = decoded['enabled'] == true;
      final list = decoded['days'] as List<dynamic>?;
      if (list != null && list.length == 7 && mounted) {
        setState(() {
          _usePerDaySchedule = enabledFlag;
          _dailySchedules = list
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _savePerDaySchedule() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _schedulePrefsKey,
        jsonEncode({
          'enabled': _usePerDaySchedule,
          'days': _dailySchedules,
        }),
      );
    } catch (_) {}
  }

  Future<void> _pickDayTime(int index, String field) async {
    final current = (_dailySchedules[index][field] ?? '08.00').toString();
    final match = RegExp(r'^([01]\d|2[0-3])[:.]([0-5]\d)$').firstMatch(current);
    final initial = match != null
        ? TimeOfDay(hour: int.parse(match.group(1)!), minute: int.parse(match.group(2)!))
        : TimeOfDay.fromDateTime(_now);
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dailySchedules[index][field] =
          '${picked.hour.toString().padLeft(2, '0')}.${picked.minute.toString().padLeft(2, '0')}';
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _daysController.dispose();
    _openController.dispose();
    _closeController.dispose();
    super.dispose();
  }

  String _fmtTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}.${dt.minute.toString().padLeft(2, '0')}';

  bool _isWeekdayAllowed(String daysText, int weekday) {
    final lower = daysText.toLowerCase();
    if (lower.contains('setiap') || lower.contains('senin - minggu') || lower.contains('senin-minggu')) {
      return true;
    }
    if (lower.contains('senin - jumat') || lower.contains('senin-jumat')) {
      return weekday >= DateTime.monday && weekday <= DateTime.friday;
    }
    if (lower.contains('senin - sabtu') || lower.contains('senin-sabtu')) {
      return weekday >= DateTime.monday && weekday <= DateTime.saturday;
    }
    if (lower.contains('sabtu - minggu') || lower.contains('sabtu-minggu')) {
      return weekday == DateTime.saturday || weekday == DateTime.sunday;
    }
    final todayName = _indonesianWeekdays[weekday - 1].toLowerCase();
    return lower.contains(todayName) || true;
  }

  bool? _evaluateRealtimeOpen() {
    final timePattern = RegExp(r'^([01]\d|2[0-3])[:.]([0-5]\d)$');
    final openMatch = timePattern.firstMatch(_openController.text.trim());
    final closeMatch = timePattern.firstMatch(_closeController.text.trim());
    if (openMatch == null || closeMatch == null) return null;
    final openMin = int.parse(openMatch.group(1)!) * 60 + int.parse(openMatch.group(2)!);
    final closeMin = int.parse(closeMatch.group(1)!) * 60 + int.parse(closeMatch.group(2)!);
    if (openMin >= closeMin) return null;
    if (!_isWeekdayAllowed(_daysController.text.trim(), _now.weekday)) return false;
    final nowMin = _now.hour * 60 + _now.minute;
    return nowMin >= openMin && nowMin < closeMin;
  }

  Future<void> _pickTime(TextEditingController controller) async {
    final timePattern = RegExp(r'^([01]\d|2[0-3])[:.]([0-5]\d)$');
    final match = timePattern.firstMatch(controller.text.trim());
    final initial = match != null
        ? TimeOfDay(hour: int.parse(match.group(1)!), minute: int.parse(match.group(2)!))
        : TimeOfDay.fromDateTime(_now);
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      controller.text = '${picked.hour.toString().padLeft(2, '0')}.${picked.minute.toString().padLeft(2, '0')}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final realtimeOpen = _evaluateRealtimeOpen();
    final dayName = _indonesianWeekdays[_now.weekday - 1];
    final currentClock = _fmtTime(_now);

    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Jam Operasional',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: realtimeOpen == true
                    ? const Color(0xFFECFDF5)
                    : (realtimeOpen == false ? const Color(0xFFFFFBEB) : AppColors.primarySoft.withValues(alpha: 0.4)),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: realtimeOpen == true
                      ? const Color(0xFFA7F3D0)
                      : (realtimeOpen == false ? const Color(0xFFFDE68A) : AppColors.borderLight),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    realtimeOpen == true ? Icons.schedule_rounded : Icons.access_time_filled_rounded,
                    size: 18,
                    color: realtimeOpen == true ? AppColors.success : const Color(0xFFD97706),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      realtimeOpen == null
                          ? 'Waktu sekarang: $dayName, $currentClock'
                          : (realtimeOpen
                              ? 'Realtime ($dayName $currentClock): BUKA sesuai jadwal'
                              : 'Realtime ($dayName $currentClock): TUTUP (di luar jadwal)'),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: realtimeOpen == true ? AppColors.success : const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.primarySoft.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Hari Buka', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _dayPresets.map((preset) {
                      final selected = _daysController.text.trim() == preset;
                      return ChoiceChip(
                        label: Text(preset, style: TextStyle(fontSize: 11, color: selected ? Colors.white : AppColors.textPrimary)),
                        selected: selected,
                        selectedColor: AppColors.primary,
                        backgroundColor: Colors.white,
                        onSelected: (_) => setState(() => _daysController.text = preset),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('input_op_days'),
                    controller: _daysController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18, color: AppColors.textPrimary),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Jam Buka', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                      const SizedBox(width: 8),
                      Flexible(
                        child: GestureDetector(
                          onTap: () => setState(() => _openController.text = _fmtTime(DateTime.now())),
                          child: const Text(
                            'Pakai Jam Sekarang',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primary),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    key: const Key('input_op_open'),
                    controller: _openController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.access_time_rounded, size: 18, color: AppColors.primary),
                        onPressed: () => _pickTime(_openController),
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Jam Tutup', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                  const SizedBox(height: 6),
                  TextField(
                    key: const Key('input_op_close'),
                    controller: _closeController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.access_time_rounded, size: 18, color: AppColors.primary),
                        onPressed: () => _pickTime(_closeController),
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Atur jadwal berbeda per hari (Senin – Minggu)',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                      ),
                      Switch(
                        value: _usePerDaySchedule,
                        onChanged: (v) => setState(() => _usePerDaySchedule = v),
                        activeThumbColor: AppColors.primary,
                      ),
                    ],
                  ),
                  if (_usePerDaySchedule) ...[
                    const SizedBox(height: 6),
                    for (int i = 0; i < _dailySchedules.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 58,
                              child: Text(
                                _dailySchedules[i]['day'].toString().substring(0, 3),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            Switch(
                              value: _dailySchedules[i]['enabled'] == true,
                              onChanged: (v) => setState(
                                () => _dailySchedules[i]['enabled'] = v,
                              ),
                              activeThumbColor: AppColors.primary,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            if (_dailySchedules[i]['enabled'] == true) ...[
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _pickDayTime(i, 'open'),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    backgroundColor: Colors.white,
                                  ),
                                  child: Text(
                                    _dailySchedules[i]['open'].toString(),
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              ),
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 4),
                                child: Text('-', style: TextStyle(fontSize: 12)),
                              ),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _pickDayTime(i, 'close'),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    backgroundColor: Colors.white,
                                  ),
                                  child: Text(
                                    _dailySchedules[i]['close'].toString(),
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              ),
                            ] else
                              const Expanded(
                                child: Text(
                                  'Tutup / Libur',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textSecondary,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Sinkronkan status Buka/Tutup toko sesuai waktu realtime saat simpan',
                          style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                        ),
                      ),
                      Switch(
                        value: _autoSyncRealtime,
                        onChanged: (v) => setState(() => _autoSyncRealtime = v),
                        activeThumbColor: AppColors.primary,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  final days = _daysController.text.trim();
                  final open = _openController.text.trim();
                  final close = _closeController.text.trim();
                  final messenger = ScaffoldMessenger.of(context);
                  if (days.isEmpty || open.isEmpty || close.isEmpty) {
                    messenger.clearSnackBars();
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Hari dan jam operasional wajib diisi'),
                        backgroundColor: AppColors.danger,
                      ),
                    );
                    return;
                  }
                  final timePattern = RegExp(r'^([01]\d|2[0-3])[:.]([0-5]\d)$');
                  final openMatch = timePattern.firstMatch(open);
                  final closeMatch = timePattern.firstMatch(close);
                  if (openMatch == null || closeMatch == null) {
                    messenger.clearSnackBars();
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Format jam harus HH.MM atau HH:MM (contoh: 08.00)'),
                        backgroundColor: AppColors.danger,
                      ),
                    );
                    return;
                  }
                  final openMinutes = int.parse(openMatch.group(1)!) * 60 + int.parse(openMatch.group(2)!);
                  final closeMinutes = int.parse(closeMatch.group(1)!) * 60 + int.parse(closeMatch.group(2)!);
                  if (openMinutes >= closeMinutes) {
                    messenger.clearSnackBars();
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Jam tutup harus lebih besar dari jam buka'),
                        backgroundColor: AppColors.danger,
                      ),
                    );
                    return;
                  }
                  final effectiveDays = _usePerDaySchedule
                      ? _dailySchedules
                          .where((e) => e['enabled'] == true)
                          .map((e) => e['day'].toString().substring(0, 3))
                          .join(', ')
                      : days;
                  final todaySched = _dailySchedules[_now.weekday - 1];
                  final saveOpen = _usePerDaySchedule && todaySched['enabled'] == true
                      ? todaySched['open'].toString()
                      : open;
                  final saveClose = _usePerDaySchedule && todaySched['enabled'] == true
                      ? todaySched['close'].toString()
                      : close;
                  unawaited(_savePerDaySchedule());
                  final syncStatus = _autoSyncRealtime
                      ? (_usePerDaySchedule
                          ? (todaySched['enabled'] == true && _evaluateRealtimeOpen() == true)
                          : _evaluateRealtimeOpen())
                      : null;
                  widget.onSave(
                    effectiveDays.isNotEmpty ? effectiveDays : days,
                    saveOpen,
                    saveClose,
                    syncStatus,
                  );
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('SIMPAN PERUBAHAN', style: TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.dark,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocationSheet extends StatefulWidget {
  final String address;
  final String postal;
  final String country;
  final double lat;
  final double lng;
  final void Function(String address, String postal, String country, double lat, double lng) onSave;

  const _LocationSheet({
    required this.address,
    required this.postal,
    required this.country,
    required this.lat,
    required this.lng,
    required this.onSave,
  });

  @override
  State<_LocationSheet> createState() => _LocationSheetState();
}

class _LocationSheetState extends State<_LocationSheet> {
  late TextEditingController _addressController;
  late TextEditingController _postalController;
  late TextEditingController _countryController;
  late double _lat;
  late double _lng;

  @override
  void initState() {
    super.initState();
    _addressController = TextEditingController(text: widget.address);
    _postalController = TextEditingController(text: widget.postal);
    _countryController = TextEditingController(text: widget.country);
    _lat = widget.lat != 0 ? widget.lat : 5.2041;
    _lng = widget.lng != 0 ? widget.lng : 97.0638;
  }

  Future<void> _pickLocationOnMap() async {
    final result = await Navigator.of(context).push<StoreLocationPickResult>(
      MaterialPageRoute(
        builder: (_) => StoreMapPickerScreen(
          initialLat: _lat,
          initialLng: _lng,
        ),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _lat = result.lat;
      _lng = result.lng;
      if (result.address.trim().isNotEmpty) {
        _addressController.text = result.address.trim();
      }
      final postal = result.postalCode.trim();
      if (postal.isNotEmpty) {
        _postalController.text = postal;
      } else {
        final match = RegExp(r'\b(\d{5})\b').firstMatch(result.address);
        if (match != null) {
          _postalController.text = match.group(1)!;
        }
      }
    });
  }

  @override
  void dispose() {
    _addressController.dispose();
    _postalController.dispose();
    _countryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Text(
                          'Lokasi Toko',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Pastikan alamat lengkap sesuai lokasi pengiriman')),
                    );
                  },
                  child: const Text('Bantuan', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.borderLight),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StoreMapPreview(
                    lat: _lat,
                    lng: _lng,
                    onTap: _pickLocationOnMap,
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _pickLocationOnMap,
                      icon: const Icon(Icons.my_location_rounded, size: 16),
                      label: const Text('Pilih Titik Lokasi via Peta GPS', style: TextStyle(fontWeight: FontWeight.w600)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        side: const BorderSide(color: AppColors.primary),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text('Alamat', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _addressController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: AppColors.primarySoft.withValues(alpha: 0.4),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Kode Pos', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _postalController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: AppColors.primarySoft.withValues(alpha: 0.4),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Negara', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _countryController,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: AppColors.primarySoft.withValues(alpha: 0.4),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        final addr = _addressController.text.trim();
                        final postal = _postalController.text.trim();
                        final country = _countryController.text.trim();
                        if (addr.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Alamat toko wajib diisi'),
                              backgroundColor: AppColors.danger,
                            ),
                          );
                          return;
                        }
                        if (postal.isNotEmpty && !RegExp(r'^\d{5,}$').hasMatch(postal)) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Kode pos harus minimal 5 digit angka'),
                              backgroundColor: AppColors.danger,
                            ),
                          );
                          return;
                        }
                        if (country.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Negara wajib diisi'),
                              backgroundColor: AppColors.danger,
                            ),
                          );
                          return;
                        }
                        widget.onSave(addr, postal, country, _lat, _lng);
                        Navigator.pop(context);
                      },
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: const Text('SIMPAN PERUBAHAN', style: TextStyle(fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.dark,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
