import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../modules/shared/settings_session.dart';

import 'package:rideon/core/services/customer_api_service.dart';

import 'ubah_profil_screen.dart';
import 'nomor_wa_screen.dart';
import 'alamat_email_screen.dart';
import 'keamanan_akun_screen.dart';
import 'lokasi_anda_screen.dart';
import 'kebijakan_privasi_screen.dart';

import 'package:rideon/features/chat/presentation/pages/chat_screen.dart';

import '../modules/pengaturan_akun/profil_header_card.dart';
import '../modules/pengaturan_akun/menu_item_tile.dart';
import '../modules/pengaturan_akun/tombol_keluar_akun.dart';

export 'ubah_profil_screen.dart';
export 'atur_posisi_foto_screen.dart';
export 'nomor_wa_screen.dart';
export 'alamat_email_screen.dart';
export 'keamanan_akun_screen.dart';
export 'lokasi_anda_screen.dart';
export 'kebijakan_privasi_screen.dart';
export '../modules/pengaturan_akun/profil_header_card.dart';
export '../modules/pengaturan_akun/menu_item_tile.dart';
export '../modules/pengaturan_akun/tombol_keluar_akun.dart';
export '../modules/shared/country_code_selector.dart';
export '../modules/atur_posisi_foto/crop_frame_painter.dart';
export '../modules/shared/sub_header_widget.dart';

/// Halaman Utama Pengaturan Akun (Clean Architecture Orchestrator)
class PengaturanAkunScreen extends StatelessWidget {
  const PengaturanAkunScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = CustomerApiService();
    return ValueListenableBuilder<int>(
      valueListenable: api.privateMediaContext,
      builder: (_, value, child) =>
          _AccountSettings(key: ValueKey(api.sessionGeneration)),
    );
  }
}

class _AccountSettings extends StatefulWidget {
  const _AccountSettings({super.key});

  @override
  State<_AccountSettings> createState() => _PengaturanAkunScreenState();
}

class _PengaturanAkunScreenState extends State<_AccountSettings> {
  final _session = SettingsSession();
  int _revision = 0;
  String _termsVersion = '';
  String _privacyVersion = '';
  bool _isPhoneVerified = false;

  String _userName = 'Pengguna RideOn';
  String _phoneNumber = '';
  String _email = 'Belum ditambahkan';
  String? _photoUrl;
  bool _isPhoneAdded = false;
  bool _isEmailAdded = false;
  bool _isEmailVerified = false;
  bool _hasPassword = true;

  @override
  void initState() {
    super.initState();
    _readCachedUser();
    _loadCurrentUserData();
  }

  void _readCachedUser() {
    final api = CustomerApiService();
    if (!api.hasSession) return;
    final name = api.cachedUserName?.trim() ?? '';
    _userName = name.isEmpty ? 'Pengguna RideOn' : name;
    _phoneNumber = api.cachedUserPhone?.trim() ?? '';
    _email = api.cachedUserEmail?.trim() ?? '';
    _isPhoneAdded = _phoneNumber.isNotEmpty;
    _isEmailAdded = _email.isNotEmpty;
    _isPhoneVerified = _isPhoneAdded && api.cachedPhoneVerified;
    _isEmailVerified = _isEmailAdded && api.cachedEmailVerified;
    _photoUrl = api.cachedAvatarUrl;
    _hasPassword = api.cachedHasPassword;
  }

  Future<void> _loadCurrentUserData() async {
    final api = CustomerApiService();
    if (!api.hasSession || !_session.unchanged) return;
    final revision = ++_revision;
    try {
      final user = await api.getMe();
      if (!mounted || !_session.unchanged || revision != _revision) return;
      setState(() {
        _userName = user.name.isEmpty ? 'Pengguna RideOn' : user.name;
        _phoneNumber = user.phone;
        _email = user.email;
        _isPhoneAdded = _phoneNumber.isNotEmpty;
        _isEmailAdded = _email.isNotEmpty;
        _isPhoneVerified = _isPhoneAdded && user.phoneVerified;
        _isEmailVerified = _isEmailAdded && user.emailVerified;
        _hasPassword = user.hasPassword;
        _photoUrl = user.avatarUrl;
        _termsVersion = user.termsVersion;
        _privacyVersion = user.privacyVersion;
      });
    } catch (_) {
      // Keep only this session's cached profile while offline.
    }
  }

  String get _policySubtitle {
    final versions = [
      if (_termsVersion.isNotEmpty) 'Syarat $_termsVersion',
      if (_privacyVersion.isNotEmpty) 'Privasi $_privacyVersion',
    ];
    return versions.isEmpty
        ? 'Ketentuan Penggunaan Platform'
        : 'Disetujui: ${versions.join(' · ')}';
  }

  Widget _buildTopHeader(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color(0xFF9F88FD),
            Color(0xFFBAA7FD),
            Color(0xFFEFEAFF),
            Color(0xFFFFFFFF),
          ],
          stops: [0.0, 0.45, 0.85, 1.0],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Row(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.arrow_back_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    'Pengaturan Akun',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1E143E),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 36),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsCard(List<Widget> children) {
    final List<Widget> dividedChildren = [];
    for (int i = 0; i < children.length; i++) {
      dividedChildren.add(children[i]);
      if (i < children.length - 1) {
        dividedChildren.add(
          Divider(
            height: 1,
            thickness: 1,
            color: Colors.white.withValues(alpha: 0.2),
            indent: 14,
            endIndent: 14,
          ),
        );
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFF6B48FC), Color(0xFFC6BCFF)],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6B48FC).withValues(alpha: 0.18),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(children: dividedChildren),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          _buildTopHeader(context),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 14.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProfilHeaderCard(
                    userName: _userName,
                    phoneNumber: _phoneNumber,
                    photoUrl: _photoUrl,
                    isVerified: _isPhoneVerified,
                  ),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.only(left: 4.0, bottom: 8.0),
                    child: Text(
                      'PENGATURAN AKUN',
                      style: GoogleFonts.roboto(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF17152B),
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  _buildSettingsCard([
                    MenuItemTile(
                      icon: Icons.person_outline_rounded,
                      title: 'Ubah Profil',
                      subtitle: 'Nama dan foto akun',
                      onTap: () async {
                        final result = await Navigator.of(context)
                            .push<Map<String, dynamic>>(
                              MaterialPageRoute(
                                builder: (context) => UbahProfilScreen(
                                  currentName: _userName,
                                  currentPhotoUrl: _photoUrl,
                                  onNameSaved: (name) {
                                    if (!mounted || !_session.unchanged) return;
                                    _revision++;
                                    setState(() => _userName = name);
                                  },
                                ),
                              ),
                            );
                        if (mounted && _session.unchanged && result != null) {
                          _revision++;
                          setState(() {
                            if (result['name'] != null &&
                                (result['name'] as String).isNotEmpty) {
                              _userName = result['name'];
                            }
                            if (result['photoUrl'] != null) {
                              _photoUrl = result['photoUrl'];
                            }
                          });
                        }
                      },
                    ),
                    MenuItemTile(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: 'Nomor WhatsApp',
                      subtitle: _isPhoneAdded
                          ? '• $_phoneNumber'
                          : 'Belum ditambahkan',
                      badgeText: _isPhoneVerified
                          ? 'Aktif'
                          : _isPhoneAdded
                          ? 'Verifikasi'
                          : '+Tambahkan',
                      badgeColor: _isPhoneVerified
                          ? const Color(0xFF8CE1D7)
                          : const Color(0xFFF2EFFF),
                      badgeTextColor: _isPhoneVerified
                          ? const Color(0xFF114B44)
                          : const Color(0xFF6B48FC),
                      onTap: () async {
                        final result = await Navigator.of(context).push<String>(
                          MaterialPageRoute(
                            builder: (context) => NomorWaScreen(
                              currentPhone: _phoneNumber,
                              isPhoneVerified: _isPhoneVerified,
                            ),
                          ),
                        );
                        if (mounted && _session.unchanged && result != null) {
                          _revision++;
                          setState(_readCachedUser);
                          _loadCurrentUserData();
                        }
                      },
                    ),
                    MenuItemTile(
                      icon: Icons.mail_outline_rounded,
                      title: 'Alamat Email',
                      subtitle: _isEmailAdded ? _email : '• Belum ditambahkan',
                      badgeText: _isEmailVerified
                          ? 'Aktif'
                          : _isEmailAdded
                          ? 'Verifikasi'
                          : '+Tambahkan',
                      badgeColor: _isEmailVerified
                          ? const Color(0xFF8CE1D7)
                          : const Color(0xFFF2EFFF),
                      badgeTextColor: _isEmailVerified
                          ? const Color(0xFF114B44)
                          : const Color(0xFF6B48FC),
                      onTap: () async {
                        final result = await Navigator.of(context).push<String>(
                          MaterialPageRoute(
                            builder: (context) => AlamatEmailScreen(
                              currentEmail: _isEmailAdded ? _email : '',
                              userPhone: _phoneNumber,
                              isEmailVerified: _isEmailVerified,
                            ),
                          ),
                        );
                        if (mounted && _session.unchanged && result != null) {
                          _revision++;
                          setState(_readCachedUser);
                          _loadCurrentUserData();
                        }
                      },
                    ),
                    MenuItemTile(
                      icon: Icons.lock_outline_rounded,
                      title: 'Keamanan Akun',
                      subtitle: _hasPassword
                          ? 'Ubah kata sandi akun'
                          : 'Buat kata sandi akun baru',
                      badgeText: _hasPassword ? null : '+Atur',
                      badgeColor: const Color(0xFFF2EFFF),
                      badgeTextColor: const Color(0xFF6B48FC),
                      onTap: () async {
                        final result = await Navigator.of(context).push<bool>(
                          MaterialPageRoute(
                            builder: (context) => const KeamananAkunScreen(),
                          ),
                        );
                        if (result == true &&
                            context.mounted &&
                            _session.unchanged) {
                          _loadCurrentUserData();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Kata sandi berhasil diperbarui!'),
                              backgroundColor: Color(0xFF6B48FC),
                            ),
                          );
                        }
                      },
                    ),
                    MenuItemTile(
                      icon: Icons.location_on_outlined,
                      title: 'Lokasi Anda',
                      subtitle: 'Atur lokasi',
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const LokasiAndaScreen(),
                          ),
                        );
                      },
                    ),
                  ]),
                  const SizedBox(height: 16),
                  _buildSettingsCard([
                    MenuItemTile(
                      icon: Icons.verified_user_outlined,
                      title: 'Kebijakan Privasi & syarat',
                      subtitle: _policySubtitle,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) =>
                                const KebijakanPrivasiScreen(),
                          ),
                        );
                      },
                    ),
                    MenuItemTile(
                      icon: Icons.support_agent_rounded,
                      title: 'Customer Service',
                      subtitle: 'Bantuan & Hubungi Layanan CS',
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const ChatScreen(
                              showBackButton: true,
                              initialShowDetail: true,
                              isCustomerService: true,
                            ),
                          ),
                        );
                      },
                    ),
                  ]),
                  const SizedBox(height: 24),
                  const TombolKeluarAkun(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
