import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/widgets/catalog_load_error.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/core/widgets/user_avatar.dart';
import 'package:rideon/features/home/presentation/modules/services_header/services_header_section.dart';

import 'header_banner_logic.dart';
import 'search_bar_widget.dart';

export 'header_banner_logic.dart';
export 'search_bar_widget.dart';

/// Komponen visual header beranda.
///
/// Tanggung jawab murni UI:
/// - Banner iklan promo atas (Figma node [1:7956] Rectangle 40, height 259px)
/// - Gradasi transisi lembut di ujung bawah banner (y=235..259) menyatu ke latar putih
/// - Floating service buttons (FlexRide, FlexFood, FlexSend pada y=219px)
/// - Top bar (Search bar + Avatar profil / Tombol Login)
class HeaderBannerView extends StatefulWidget {
  final bool isLoggedIn;
  final String? userName;
  final String? photoUrl;
  final VoidCallback? onLoginTap;
  final VoidCallback? onProfileTap;
  final VoidCallback? onSearchTap;
  final int? activeServiceIndex;
  final Function(int index)? onServiceTap;

  const HeaderBannerView({
    super.key,
    this.isLoggedIn = true,
    this.userName,
    this.photoUrl,
    this.onLoginTap,
    this.onProfileTap,
    this.onSearchTap,
    this.activeServiceIndex,
    this.onServiceTap,
  });

  @override
  State<HeaderBannerView> createState() => _HeaderBannerViewState();
}

class _HeaderBannerViewState extends State<HeaderBannerView>
    with WidgetsBindingObserver {
  late Future<String> _bannerUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bannerUrl = _loadBanner();
  }

  Future<String> _loadBanner() => CustomerApiService.enableLocalFallback
      ? Future.value('')
      : CustomerApiService().getHomeBannerUrl();

  void _refreshBanner() => setState(() => _bannerUrl = _loadBanner());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshBanner();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectivePhotoUrl = HeaderBannerLogic.resolvePhotoUrl(
      explicitUrl: widget.photoUrl,
    );
    final effectiveUserName =
        HeaderBannerLogic.resolveUserName(explicitName: widget.userName) ??
        'User';

    return SizedBox(
      height: 304,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 1. Background Banner Image (Height 259 matching Figma Rectangle 40)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 259,
            child: FutureBuilder<String>(
              future: _bannerUrl,
              builder: (_, snapshot) {
                final url = snapshot.data ?? '';
                Widget surface({Widget? child}) => ColoredBox(
                  color: const Color(0xFFEDE6FF),
                  child: Center(child: child),
                );
                Widget retry(String message) => surface(
                  child: CatalogLoadError(
                    message: message,
                    onRetry: _refreshBanner,
                  ),
                );
                if (snapshot.connectionState != ConnectionState.done) {
                  return surface(
                    child: const CircularProgressIndicator(strokeWidth: 2),
                  );
                }
                if (snapshot.hasError) return retry('Banner gagal dimuat.');
                if (url.isEmpty) return surface();
                return RideOnNetworkImage(
                  imageUrl: url,
                  width: double.infinity,
                  height: 259,
                  alignment: Alignment.topCenter,
                  fallback: retry('Gambar banner tidak tersedia.'),
                );
              },
            ),
          ),

          // 2. Top Dark Gradient (Membuat Search Bar & Status Bar kontras tajam)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 85,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // 3. Bottom Soft Fade Transition (Hanya di ujung bawah banner y=235..259 agar es & kaleng tetap bening)
          Positioned(
            left: 0,
            right: 0,
            top: 235,
            height: 25,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.0),
                    Colors.white.withValues(alpha: 0.70),
                    Colors.white,
                  ],
                  stops: const [0.0, 0.60, 1.0],
                ),
              ),
            ),
          ),

          // 4. Floating Service Buttons (FlexRide, FlexFood, FlexSend mengambang presisi y=219 Figma node [1:7957])
          Positioned(
            left: 0,
            right: 0,
            top: 219,
            child: ServicesHeaderSection(
              initialSelectedIndex: widget.activeServiceIndex,
              onServiceTap: widget.onServiceTap,
            ),
          ),

          // 5. Top Bar: Search Bar + Avatar / Tombol Login
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: HomeSearchBar(
                        key: const Key('home_search_bar'),
                        onTap: widget.onSearchTap,
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (widget.isLoggedIn)
                      GestureDetector(
                        key: const Key('home_avatar_btn'),
                        onTap: widget.onProfileTap,
                        child: UserAvatar(
                          photoUrl: effectivePhotoUrl,
                          name: effectiveUserName,
                          size: 40,
                          borderWidth: 2,
                          borderColor: Colors.white,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.15),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                      )
                    else
                      GestureDetector(
                        key: const Key('home_login_btn'),
                        onTap: widget.onLoginTap,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.1),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Text(
                            'Login',
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
