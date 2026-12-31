import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../aktivitas/presentation/pages/aktivitas_screen.dart';
import '../../../../core/models/customer_models.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/services/customer_api_service.dart';
import '../../../auth/presentation/pages/login_screen.dart';
import '../../../chat/presentation/pages/chat_screen.dart';
import '../../../favorit/presentation/pages/favorit_screen.dart';
import '../../../flexfood/presentation/pages/flexfood_screen.dart';
import '../../../flexride/presentation/pages/flexride_screen.dart';
import '../../../flexsend/presentation/pages/flexsend_screen.dart';
import '../../../home/presentation/pages/beranda_screen.dart';
import '../../../home/presentation/pages/global_search_screen.dart';
import '../../../pengaturan/presentation/pages/pengaturan_akun_screen.dart';
import '../../../wallet/presentation/pages/dompet_screen.dart';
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

  const MainScreen({
    super.key,
    this.initialIndex = 0,
    this.isLoggedIn,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  late int _currentIndex;
  String? _userName;
  String? _photoUrl;
  int _berandaRefreshTick = 0;
  int _favoritRefreshTick = 0;
  int _dompetRefreshTick = 0;
  int _aktivitasRefreshTick = 0;
  int _chatRefreshTick = 0;
  bool _isRedirectingUnauthorized = false;

  bool get _isLoggedIn {
    if (widget.isLoggedIn != null) return widget.isLoggedIn!;
    if (CustomerApiService().hasSession) return true;
    try {
      return FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return true;
    }
  }

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    CustomerApiService.unauthorizedSessionNotifier
        .addListener(_onUnauthorizedSession);
    _loadUserData(notify: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppUpdateService().checkAndPromptUpdate(context);
    });
  }

  @override
  void dispose() {
    CustomerApiService.unauthorizedSessionNotifier
        .removeListener(_onUnauthorizedSession);
    super.dispose();
  }

  void _onUnauthorizedSession() {
    _handleUnauthorizedSession();
  }

  Future<void> _handleUnauthorizedSession() async {
    if (_isRedirectingUnauthorized || !mounted) return;
    _isRedirectingUnauthorized = true;
    await CustomerApiService().logout();
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  void _loadUserData({bool notify = true}) {
    final api = CustomerApiService();
    if (api.hasSession) {
      final nextName = api.cachedUserName ?? _userName;
      final cachedAvt = api.cachedAvatarUrl;
      final nextPhoto = (cachedAvt != null && cachedAvt.isNotEmpty)
          ? api.resolveUrl(cachedAvt)
          : _photoUrl;
      if (notify && mounted) {
        setState(() {
          _userName = nextName;
          _photoUrl = nextPhoto;
        });
      } else {
        _userName = nextName;
        _photoUrl = nextPhoto;
      }
      api.getMe().then<void>((u) {
        if (!mounted) return;
        setState(() {
          _userName = u.name;
          _photoUrl =
              u.avatarUrl.isNotEmpty ? api.resolveUrl(u.avatarUrl) : null;
        });
      }).catchError((Object err) {
        if (err is CustomerApiException && err.statusCode == 401) {
          _handleUnauthorizedSession();
        }
      });
      return;
    }

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        if (notify && mounted) {
          setState(() {
            _userName = user.displayName;
            _photoUrl = user.photoURL;
          });
        } else {
          _userName = user.displayName;
          _photoUrl = user.photoURL;
        }
      }
    } catch (_) {}
  }

  void _navigateToLogin() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const LoginScreen(),
      ),
    );
  }

  void _navigateToPengaturan() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const PengaturanAkunScreen(),
      ),
    );
    _loadUserData();
  }

  void _openGlobalSearch() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const GlobalSearchScreen(),
      ),
    );
  }

  Future<void> _onServiceTap(int serviceIndex) async {
    if (serviceIndex == 0) {
      // FlexRide
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const FlexRideScreen(),
        ),
      );
    } else if (serviceIndex == 1) {
      // FlexFood
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const FlexFoodScreen(),
        ),
      );
    } else if (serviceIndex == 2) {
      // FlexSend
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const FlexSendScreen(),
        ),
      );
    }
    if (mounted) {
      setState(() => _berandaRefreshTick++);
    }
  }

  Future<void> _openActiveOrderTracking(CustomerOrder order) async {
    final svc = order.serviceType.trim().toUpperCase();
    Widget screen;
    if (svc == 'FLEX_FOOD') {
      screen = FlexFoodScreen(initialActiveOrder: order);
    } else if (svc == 'FLEX_SEND') {
      screen = FlexSendScreen(initialActiveOrder: order);
    } else {
      screen = FlexRideScreen(initialActiveOrder: order);
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
    );
    if (mounted) {
      setState(() => _berandaRefreshTick++);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentIndex != 0) {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() => _currentIndex = 0);
        }
      },
      child: Scaffold(
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          BerandaScreen(
            active: _currentIndex == 0,
            isLoggedIn: _isLoggedIn,
            userName: _userName,
            photoUrl: _photoUrl,
            refreshTick: _berandaRefreshTick,
            onLoginTap: _navigateToLogin,
            onProfileTap: _navigateToPengaturan,
            onSearchTap: _openGlobalSearch,
            onServiceTap: _onServiceTap,
            onActiveOrderTap: _openActiveOrderTracking,
            onFoodTap: (food) async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => FlexFoodScreen(
                    initialState: FlexFoodState.grid,
                    initialStoreId:
                        food.storeId.isNotEmpty ? food.storeId : null,
                    initialFood: {
                      'menuId': food.menuId,
                      'storeId': food.storeId,
                      'title': food.title,
                      'desc': food.description,
                      'rating': food.rating,
                      'resto': food.storeName.isNotEmpty
                          ? food.storeName
                          : food.description,
                      'category': food.category,
                      'price': food.price,
                      'priceInt': food.priceInt,
                      'image': food.imageAsset,
                      'customizationJson': food.customizationJson,
                      'storeLat': food.storeLat,
                      'storeLng': food.storeLng,
                    },
                  ),
                ),
              );
            },
            onFoodImageTap: (food) {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => FlexFoodScreen(
                    initialState: FlexFoodState.grid,
                    initialStoreId:
                        food.storeId.isNotEmpty ? food.storeId : null,
                    openCustomizationDirectly: true,
                    initialFood: {
                      'menuId': food.menuId,
                      'storeId': food.storeId,
                      'title': food.title,
                      'desc': food.description,
                      'rating': food.rating,
                      'resto': food.storeName.isNotEmpty
                          ? food.storeName
                          : food.description,
                      'category': food.category,
                      'price': food.price,
                      'priceInt': food.priceInt,
                      'image': food.imageAsset,
                      'customizationJson': food.customizationJson,
                      'storeLat': food.storeLat,
                      'storeLng': food.storeLng,
                    },
                  ),
                ),
              );
              if (mounted) {
                setState(() => _berandaRefreshTick++);
              }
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
          DompetScreen(
            refreshTick: _dompetRefreshTick,
            onBack: () => setState(() => _currentIndex = 0),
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
      bottomNavigationBar: CustomBottomNavBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() {
            _currentIndex = index;
            if (index == 0) _berandaRefreshTick++;
            if (index == 1) _favoritRefreshTick++;
            if (index == 2) _dompetRefreshTick++;
            if (index == 3) _aktivitasRefreshTick++;
            if (index == 4) _chatRefreshTick++;
          });
        },
      ),
      ),
    );
  }
}
