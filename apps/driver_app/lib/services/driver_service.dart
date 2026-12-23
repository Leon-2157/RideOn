import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'driver_api_service.dart';

/// Service untuk menangani Autentikasi dan Tracking Driver (RTDB tanpa Firestore).
class DriverService {
  final FirebaseAuth? _authInstance;
  final FirebaseDatabase? _rtdbInstance;
  final GoogleSignIn? _googleSignInInstance;

  DriverService({
    FirebaseAuth? auth,
    FirebaseDatabase? rtdb,
    GoogleSignIn? googleSignIn,
  })  : _authInstance = auth,
        _rtdbInstance = rtdb,
        _googleSignInInstance = googleSignIn;

  FirebaseAuth? get _auth {
    if (_authInstance != null) return _authInstance;
    try {
      return FirebaseAuth.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseDatabase? get _rtdb {
    if (_rtdbInstance != null) return _rtdbInstance;
    try {
      return FirebaseDatabase.instance;
    } catch (_) {
      return null;
    }
  }

  static const String _webClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  GoogleSignIn get _googleSignIn =>
      _googleSignInInstance ??
      GoogleSignIn(
        serverClientId: _webClientId.isNotEmpty ? _webClientId : null,
      );

  User? get currentDriver => _auth?.currentUser;

  String? _resolveDriverId(String? explicitDriverId) {
    if (explicitDriverId != null && explicitDriverId.isNotEmpty) {
      return explicitDriverId;
    }
    final cached = DriverApiService().cachedDriverId;
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }
    return currentDriver?.uid;
  }

  /// Token ID Google terbaru hasil `signInWithGoogle()` untuk verifikasi backend.
  String? lastGoogleIdToken;

  /// Sign In Google untuk Driver
  Future<UserCredential?> signInWithGoogle() async {
    final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
    if (googleUser == null) return null;

    final GoogleSignInAuthentication googleAuth =
        await googleUser.authentication;
    lastGoogleIdToken = googleAuth.idToken;

    final AuthCredential credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final auth = _auth;
    if (auth == null) return null;

    return auth.signInWithCredential(credential);
  }

  /// Sign In Email & Password Driver
  Future<UserCredential> signInWithEmailPassword({
    required String email,
    required String password,
  }) async {
    final auth = _auth;
    if (auth == null) {
      throw StateError('Firebase Auth is not initialized');
    }
    return auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
  }

  static Map<String, dynamic> buildLocationPayload({
    required String driverId,
    required double lat,
    required double lng,
    required double heading,
    required bool isOnline,
    required String serviceType,
    Object? updatedAt,
  }) =>
      {
        'driver_id': driverId,
        'lat': lat,
        'lng': lng,
        'heading': heading,
        'is_online': isOnline,
        'service_type': serviceType,
        'updated_at': updatedAt ?? ServerValue.timestamp,
      };

  /// Update Lokasi GPS Driver ke Realtime Database (`driver_locations/{driverId}`)
  /// menggunakan kontrak key tunggal `lat`, `lng`, `heading`, `is_online`, `driver_id`.
  Future<void> updateDriverLocation({
    required double latitude,
    required double longitude,
    required double heading,
    required bool isOnline,
    required String serviceType,
    String? driverId,
  }) async {
    try {
      final uid = _resolveDriverId(driverId);
      final rtdb = _rtdb;
      if (uid == null || uid.isEmpty || rtdb == null) return;

      final locationRef = rtdb.ref('driver_locations/$uid');
      await locationRef.update(
        buildLocationPayload(
          driverId: uid,
          lat: latitude,
          lng: longitude,
          heading: heading,
          isOnline: isOnline,
          serviceType: serviceType,
        ),
      );
    } catch (_) {
      // Graceful fallback for offline/headless test environments
    }
  }

  /// Set Status Online / Offline Driver dan daftarkan `onDisconnect()` RTDB
  /// agar status otomatis berubah menjadi offline bila koneksi terputus mendadak.
  Future<void> setDriverPresence(bool isOnline, {String? driverId}) async {
    try {
      final uid = _resolveDriverId(driverId);
      final rtdb = _rtdb;
      if (uid == null || uid.isEmpty || rtdb == null) return;

      final presenceRef = rtdb.ref('driver_presence/$uid');
      final locationRef = rtdb.ref('driver_locations/$uid');

      if (isOnline) {
        await presenceRef.onDisconnect().update({
          'is_online': false,
          'last_seen': ServerValue.timestamp,
        });
        await locationRef.onDisconnect().update({
          'is_online': false,
          'updated_at': ServerValue.timestamp,
        });
      }

      await presenceRef.set({
        'is_online': isOnline,
        'last_seen': ServerValue.timestamp,
      });
      await locationRef.update({
        'driver_id': uid,
        'is_online': isOnline,
        'updated_at': ServerValue.timestamp,
      });
    } catch (_) {
      // Graceful error handling for offline/mock environments
    }
  }

  /// Sign Out
  Future<void> signOut() async {
    try {
      await setDriverPresence(false);
      if (_googleSignInInstance != null || currentDriver != null) {
        await _googleSignIn.signOut();
      }
      await _auth?.signOut();
    } catch (_) {
      // Graceful fallback for test/offline environments
    }
  }
}
