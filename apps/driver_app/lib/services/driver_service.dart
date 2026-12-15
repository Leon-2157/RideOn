import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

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

  GoogleSignIn get _googleSignIn => _googleSignInInstance ?? GoogleSignIn();

  User? get currentDriver => _auth?.currentUser;

  /// Sign In Google untuk Driver
  Future<UserCredential?> signInWithGoogle() async {
    try {
      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
      if (googleUser == null) return null;

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;

      final AuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final auth = _auth;
      if (auth == null) return null;

      return await auth.signInWithCredential(credential);
    } catch (e) {
      rethrow;
    }
  }

  /// Sign In Email & Password Driver
  Future<UserCredential> signInWithEmailPassword({
    required String email,
    required String password,
  }) async {
    try {
      final auth = _auth;
      if (auth == null) {
        throw StateError('Firebase Auth is not initialized');
      }
      final credential = await auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      return credential;
    } catch (e) {
      rethrow;
    }
  }

  @visibleForTesting
  static Map<String, dynamic> buildLocationPayload({
    required String driverId,
    required double lat,
    required double lng,
    double heading = 0,
    required bool isOnline,
    required String serviceType,
    Object? updatedAt,
  }) {
    return {
      'driver_id': driverId,
      'lat': lat,
      'lng': lng,
      'heading': heading,
      'is_online': isOnline,
      'service_type': serviceType,
      'updated_at': updatedAt ?? ServerValue.timestamp,
    };
  }

  /// Update Lokasi GPS Driver ke Realtime Database (Radar Driver)
  Future<void> updateDriverLocation({
    required double latitude,
    required double longitude,
    required double heading,
    required bool isOnline,
    required String serviceType,
    String? driverId,
  }) async {
    try {
      final uid = (driverId != null && driverId.isNotEmpty)
          ? driverId
          : currentDriver?.uid;
      final rtdb = _rtdb;
      if (uid == null || uid.isEmpty || rtdb == null) return;

      final locationRef = rtdb.ref('driver_locations/$uid');
      if (isOnline) {
        await locationRef.onDisconnect().update({
          'is_online': false,
          'updated_at': ServerValue.timestamp,
        });
      }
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

  Future<void> setDriverOffline(String driverId) async {
    try {
      final rtdb = _rtdb;
      if (driverId.isEmpty || rtdb == null) return;
      await rtdb.ref('driver_locations/$driverId').update({
        'is_online': false,
        'updated_at': ServerValue.timestamp,
      });
      await setDriverPresence(false, driverId: driverId);
    } catch (_) {}
  }

  /// Set Status Online / Offline Driver
  Future<void> setDriverPresence(bool isOnline, {String? driverId}) async {
    try {
      final uid = (driverId != null && driverId.isNotEmpty)
          ? driverId
          : currentDriver?.uid;
      final rtdb = _rtdb;
      if (uid == null || uid.isEmpty || rtdb == null) return;

      final presenceRef = rtdb.ref('driver_presence/$uid');
      if (isOnline) {
        await presenceRef.onDisconnect().update({
          'is_online': false,
          'last_seen': ServerValue.timestamp,
        });
      }
      await presenceRef.update({
        'is_online': isOnline,
        'last_seen': ServerValue.timestamp,
      });
    } catch (_) {
      // Graceful fallback for offline/headless test environments
    }
  }

  /// Sign Out
  Future<void> signOut() async {
    try {
      if (currentDriver != null) {
        await setDriverPresence(false);
      }
      if (_googleSignInInstance != null || currentDriver != null) {
        await _googleSignIn.signOut();
      }
      await _auth?.signOut();
    } catch (_) {
      // Graceful fallback for test/offline environments
    }
  }
}
