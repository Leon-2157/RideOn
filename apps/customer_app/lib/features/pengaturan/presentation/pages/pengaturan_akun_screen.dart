import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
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
import '../modules/pengaturan_akun/pengaturan_dialogs_and_sheets.dart';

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
export '../modules/alamat_email/email_verification_dialog.dart';
export '../modules/shared/country_code_selector.dart';
export '../modules/atur_posisi_foto/crop_frame_painter.dart';
export '../modules/shared/sub_header_widget.dart';

/// Halaman Utama Pengaturan Akun (Clean Architecture Orchestrator)
class PengaturanAkunScreen extends StatefulWidget {
  const PengaturanAkunScreen({super.key});

  @override
  State<PengaturanAkunScreen> createState() => _PengaturanAkunScreenState();
}

class _PengaturanAkunScreenState extends State<PengaturanAkunScreen> {
  static const String _kThemePrefKey = 'customer_theme_preference';

  String _selectedTheme = 'Ikuti Sistem';
  String _userName =
      CustomerApiService.enableLocalFallback ? 'Peter' : 'Pengguna RideOn';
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
    final api = CustomerApiService();
    if ((api.cachedUserName ?? '').trim().isNotEmpty) {
      _userName = api.cachedUserName!.trim();
    }
    if ((api.cachedUserPhone ?? '').trim().isNotEmpty) {
      _phoneNumber = api.cachedUserPhone!.trim();
      _isPhoneAdded = true;
    }
    if ((api.cachedUserEmail ?? '').trim().isNotEmpty) {
      _email = api.cachedUserEmail!.trim();
      _isEmailAdded = true;
      _isEmailVerified = true;
    }
    if ((api.cachedAvatarUrl ?? '').trim().isNotEmpty) {
      _photoUrl = api.resolveUrl(api.cachedAvatarUrl!.trim());
    }
    _hasPassword = api.cachedHasPassword;
    _loadThemePreference();
    _loadCurrentUserData();
  }

  Future<void> _loadThemePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_kThemePrefKey);
      if (saved != null && saved.isNotEmpty && mounted) {
        setState(() => _selectedTheme = saved);
      }
    } catch (_) {}
  }

  Future<void> _saveThemePreference(String theme) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kThemePrefKey, theme);
    } catch (_) {}
  }

  void _loadCurrentUserData() {
    final api = CustomerApiService();
    if (api.hasSession) {
      api.getMe().then<void>((u) {
        if (!mounted) return;
        setState(() {
          _userName = u.name.isNotEmpty ? u.name : _userName;
          _phoneNumber = u.phone;
          _isPhoneAdded = u.phone.isNotEmpty;
          _email = u.email.isNotEmpty ? u.email : 'Belum ditambahkan';
          _isEmailAdded = u.email.isNotEmpty;
          _isEmailVerified = u.email.isNotEmpty;
          if (u.avatarUrl.isNotEmpty) {
            _photoUrl = api.resolveUrl(u.avatarUrl);
          }
        });
      }).catchError((_) {});
      return;
    }

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        if (user.displayName != null && user.displayName!.isNotEmpty) {
          setState(() => _userName = user.displayName!);
        }
        if (user.phoneNumber != null && user.phoneNumber!.trim().isNotEmpty) {
          setState(() {
            _phoneNumber = user.phoneNumber!;
            _isPhoneAdded = true;
          });
        }
        if (user.photoURL != null && user.photoURL!.isNotEmpty) {
          setState(() => _photoUrl = user.photoURL);
        }
        final email = (user.email ?? '').trim();
        if (email.isNotEmpty &&
            !email.endsWith('@rideon.id') &&
            user.emailVerified) {
          setState(() {
            _email = email;
            _isEmailAdded = true;
            _isEmailVerified = true;
          });
        }
      }
    } catch (_) {}
  }

  void _showThemeBottomSheet() {
    showPengaturanThemeBottomSheet(
      context,
      currentTheme: _selectedTheme,
      onThemeSaved: (theme) async {
        setState(() => _selectedTheme = theme);
        await _saveThemePreference(theme);
      },
    );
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
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProfilHeaderCard(
                    userName: _userName,
                    phoneNumber: _phoneNumber,
                    photoUrl: _photoUrl,
                    isVerified: _isPhoneAdded,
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
                            ),
                          ),
                        );
                        if (result != null) {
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
                      icon: Icons.palette_outlined,
                      title: 'Ubah Tema',
                      subtitle: 'Tema: $_selectedTheme',
                      onTap: _showThemeBottomSheet,
                    ),
                    MenuItemTile(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: 'Nomor WhatsApp',
                      subtitle: _isPhoneAdded
                          ? '• $_phoneNumber'
                          : 'Belum ditambahkan',
                      badgeText: _isPhoneAdded ? 'Aktif' : '+Tambahkan',
                      badgeColor: _isPhoneAdded
                          ? const Color(0xFF8CE1D7)
                          : const Color(0xFFF2EFFF),
                      badgeTextColor: _isPhoneAdded
                          ? const Color(0xFF114B44)
                          : const Color(0xFF6B48FC),
                      onTap: () async {
                        final result = await Navigator.of(context).push<String>(
                          MaterialPageRoute(
                            builder: (context) => NomorWaScreen(
                              currentPhone: _isPhoneAdded ? _phoneNumber : '',
                            ),
                          ),
                        );
                        if (result != null && result.trim().isNotEmpty) {
                          setState(() {
                            _phoneNumber = result.trim();
                            _isPhoneAdded = true;
                          });
                          _loadCurrentUserData();
                        }
                      },
                    ),
                    MenuItemTile(
                      icon: Icons.mail_outline_rounded,
                      title: 'Alamat Email',
                      subtitle: (_isEmailAdded && _isEmailVerified)
                          ? _email
                          : '• Belum ditambahkan',
                      badgeText: (_isEmailAdded && _isEmailVerified)
                          ? 'Aktif'
                          : '+Tambahkan',
                      badgeColor: const Color(0xFF8CE1D7),
                      badgeTextColor: const Color(0xFF114B44),
                      onTap: () async {
                        final result = await Navigator.of(context).push<String>(
                          MaterialPageRoute(
                            builder: (context) => AlamatEmailScreen(
                              currentEmail: (_isEmailAdded && _isEmailVerified)
                                  ? _email
                                  : '',
                              userPhone: _phoneNumber,
                              isEmailVerified: _isEmailVerified,
                            ),
                          ),
                        );
                        if (result != null) {
                          setState(() {
                            _email = result;
                            _isEmailAdded = true;
                            _isEmailVerified = true;
                          });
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
                        if (result == true && context.mounted) {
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
                      subtitle: 'Ketentuan Penggunaan Platform',
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const KebijakanPrivasiScreen(),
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
