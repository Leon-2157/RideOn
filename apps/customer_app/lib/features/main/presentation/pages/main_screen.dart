import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../aktivitas/presentation/pages/aktivitas_screen.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/services/customer_api_service.dart';
import '../../../../core/services/customer_push_service.dart';
import '../../../auth/presentation/pages/login_screen.dart';
import '../../../chat/presentation/pages/chat_screen.dart';
import '../../../favorit/presentation/pages/favorit_screen.dart';
import '../../../flexfood/presentation/pages/flexfood_screen.dart';
import '../../../flexride/presentation/pages/flexride_screen.dart';
import '../../../flexsend/presentation/pages/flexsend_screen.dart';
import '../../../home/presentation/pages/beranda_screen.dart';
import '../../../home/presentation/pages/global_search_screen.dart';
import '../../../pengaturan/presentation/pages/pengaturan_akun_screen.dart';
import '../modules/navigation/custom_bottom_nav_bar.dart';

export '../modules/navigation/custom_bottom_nav_bar.dart';

/// MainScreen containing the BottomNavigationBar strictly matching Figma:
/// - Tab 0: Beranda
/// - Tab 1: Favorite
/// - Tab 2: Aktivitas
/// - Tab 3: chat
class MainScreen extends StatefulWidget {
  final int initialIndex;
  final bool? isLoggedIn;
  final CustomerPushService? pushService;

  const MainScreen({
    super.key,
    this.initialIndex = 0,
    this.isLoggedIn,
    this.pushService,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  late int _currentIndex;
  String? _userName;
  String? _photoUrl;
  int _favoritRefreshTick = 0;
  int _aktivitasRefreshTick = 0;
  int _chatRefreshTick = 0;
  bool _isRedirectingUnauthorized = false;
  VoidCallback? _detachPush;

  bool get _isLoggedIn =>
      CustomerApiService().hasSession ||
      (CustomerApiService.enableLocalFallback && widget.isLoggedIn == true);

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    CustomerApiService.unauthorizedSessionNotifier.addListener(
      _onUnauthorizedSession,
    );
    _loadUserData(notify: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final push = widget.pushService ?? CustomerPushService.instance;
      _detachPush = push.attach(
        onForeground: (route) {
          if (!mounted || ModalRoute.of(context)?.isActive != true) return;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: const Text('Ada pembaruan pesanan.'),
              action: SnackBarAction(
                label: 'Lihat',
                onPressed: () => push.open(route),
              ),
            ),
          );
        },
        onOpen: (order) {
          if (!mounted || ModalRoute.of(context)?.isActive != true) return;
          AktivitasScreen.openOrder(context, order);
        },
      );
      AppUpdateService().checkAndPromptUpdate(context);
    });
  }

  @override
  void dispose() {
    _detachPush?.call();
    CustomerApiService.unauthorizedSessionNotifier.removeListener(
      _onUnauthorizedSession,
    );
    super.dispose();
  }

  void _onUnauthorizedSession() {
    _handleUnauthorizedSession();
  }

  Future<void> _handleUnauthorizedSession() async {
    if (_isRedirectingUnauthorized || !mounted) return;
    _isRedirectingUnauthorized = true;
    final generation = CustomerApiService().sessionGeneration;
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    if (!mounted || generation != CustomerApiService().sessionGeneration) {
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  void _loadUserData({bool notify = true}) {
    final api = CustomerApiService();
    if (api.hasSession) {
      final nextName = api.cachedUserName;
      final cachedAvt = api.cachedAvatarUrl;
      final nextPhoto = (cachedAvt != null && cachedAvt.isNotEmpty)
          ? cachedAvt
          : null;
      if (notify && mounted) {
        setState(() {
          _userName = nextName;
          _photoUrl = nextPhoto;
        });
      } else {
        _userName = nextName;
        _photoUrl = nextPhoto;
      }
      final generation = api.sessionGeneration;
      api
          .getMe()
          .then<void>((u) {
            if (!mounted || generation != api.sessionGeneration) return;
            setState(() {
              _userName = u.name;
              _photoUrl = u.avatarUrl.isNotEmpty ? u.avatarUrl : null;
            });
          })
          .catchError((Object _) {});
      return;
    }
    _userName = null;
    _photoUrl = null;
  }

  void _navigateToLogin() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (context) => const LoginScreen()));
  }

  void _navigateToPengaturan() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const PengaturanAkunScreen()),
    );
    _loadUserData();
  }

  void _openGlobalSearch() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (context) => const GlobalSearchScreen()));
  }

  void _onServiceTap(int serviceIndex) {
    if (serviceIndex == 0) {
      // FlexRide
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (context) => const FlexRideScreen()));
    } else if (serviceIndex == 1) {
      // FlexFood
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (context) => const FlexFoodScreen()));
    } else if (serviceIndex == 2) {
      // FlexSend
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (context) => const FlexSendScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          BerandaScreen(
            isLoggedIn: _isLoggedIn,
            userName: _userName,
            photoUrl: _photoUrl,
            onLoginTap: _navigateToLogin,
            onProfileTap: _navigateToPengaturan,
            onSearchTap: _openGlobalSearch,
            onServiceTap: _onServiceTap,
            onFoodTap: (food) {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => FlexFoodScreen(
                    initialState: FlexFoodState.grid,
                    initialStoreId: food.storeId.isNotEmpty
                        ? food.storeId
                        : null,
                    initialFood: {
                      'menuId': food.menuId,
                      'storeId': food.storeId,
                      'title': food.title,
                      'desc': food.description,
                      'resto': food.storeName.isNotEmpty
                          ? food.storeName
                          : food.description,
                      'category': food.category,
                      'price': food.price,
                      'priceInt': food.priceInt,
                      'image': food.imageAsset,
                      'galleryImageUrls': food.galleryImageUrls,
                      'customizationJson': food.customizationJson,
                      'stock': food.stock,
                      'storeAddress': food.storeAddress,
                      'storeLat': food.storeLat,
                      'storeLng': food.storeLng,
                    },
                  ),
                ),
              );
            },
          ),
          FavoritScreen(
            refreshTick: _favoritRefreshTick,
            onBack: () => setState(() => _currentIndex = 0),
            onSelectFood: (food) {
              final sid = (food['storeId'] ?? '').toString();
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => FlexFoodScreen(
                    initialState: FlexFoodState.grid,
                    initialStoreId: sid.isNotEmpty ? sid : null,
                    initialFood: food,
                  ),
                ),
              );
            },
          ),
          AktivitasScreen(
            refreshTick: _aktivitasRefreshTick,
            onBack: () => setState(() => _currentIndex = 0),
          ),
          ChatScreen(
            refreshTick: _chatRefreshTick,
            initialShowDetail: false,
            onBack: () => setState(() => _currentIndex = 0),
          ),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_currentIndex == 0)
            ValueListenableBuilder(
              valueListenable: CustomerApiService().activeOrder,
              builder: (context, order, _) {
                if (order == null) return const SizedBox.shrink();
                return TextButton.icon(
                  icon: const Icon(Icons.receipt_long_rounded),
                  label: const Text('Lanjutkan pesanan aktif'),
                  onPressed: () => AktivitasScreen.openOrder(context, order),
                );
              },
            ),
          CustomBottomNavBar(
            currentIndex: _currentIndex,
            onTap: (index) {
              FocusManager.instance.primaryFocus?.unfocus();
              setState(() {
                _currentIndex = index;
                if (index == 1) _favoritRefreshTick++;
                if (index == 2) _aktivitasRefreshTick++;
                if (index == 3) _chatRefreshTick++;
              });
            },
          ),
        ],
      ),
    );
  }
}
