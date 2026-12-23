import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/models/auth_models.dart';
import '../../../core/services/customer_api_service.dart';
import '../../../core/services/customer_environment.dart';
import '../../../core/services/customer_policy.dart';

class AuthService {
  static const _webClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  final _api = CustomerApiService();
  final GoogleSignIn? _testGoogle;
  final FirebaseAuth? _testFirebase;

  AuthService() : _testGoogle = null, _testFirebase = null;

  @visibleForTesting
  AuthService.forGoogleTest({
    required GoogleSignIn google,
    required FirebaseAuth firebase,
  }) : _testGoogle = google,
       _testFirebase = firebase;

  String normalizePhoneNumber(String phone) {
    final clean = phone.trim().replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.startsWith('0')) return '+62${clean.substring(1)}';
    if (clean.startsWith('62')) return '+$clean';
    return clean;
  }

  Future<void> requireSession(
    ({String token, CustomerUser user}) result, {
    bool google = false,
    String? registeredPhone,
  }) async {
    final user = result.user;
    final registrationComplete =
        registeredPhone == null ||
        (CustomerPolicy.available &&
            user.phoneVerified &&
            normalizePhoneNumber(user.phone) == registeredPhone &&
            user.termsVersion == CustomerPolicy.version &&
            user.privacyVersion == CustomerPolicy.version);
    final generation = _api.sessionGeneration;
    final current =
        _api.hasSession &&
        await _api.getToken() == result.token &&
        _api.sessionGeneration == generation &&
        _api.cachedUserId == user.id;
    if (result.token.trim().isNotEmpty &&
        user.id.trim().isNotEmpty &&
        current &&
        registrationComplete &&
        user.role == 'CUSTOMER' &&
        user.status == 'ACTIVE' &&
        (!google || CustomerApiService.completeGoogleProfile(user))) {
      return;
    }
    if (current) {
      await _api.logout();
    }
    throw const FormatException('Sesi atau verifikasi akun belum lengkap.');
  }

  Future<bool> signInWithGoogle() async {
    if (_testGoogle == null
        ? !CustomerEnvironment.firebase
        : !CustomerEnvironment.qa || _api.clientOverride == null) {
      throw StateError('Google tidak tersedia.');
    }
    final generation = _api.sessionGeneration;
    final GoogleSignInAccount? account;
    final GoogleSignInAuthentication google;
    try {
      account =
          await (_testGoogle ??
                  GoogleSignIn(
                    serverClientId: _webClientId.isEmpty ? null : _webClientId,
                  ))
              .signIn();
      if (account == null) return false;
      google = await account.authentication;
    } on PlatformException catch (error) {
      if (error.code == GoogleSignIn.kSignInCanceledError) return false;
      rethrow;
    }
    if (_api.sessionGeneration != generation ||
        !isValidCustomerEmail(account.email) ||
        ((google.idToken ?? '').trim().isEmpty &&
            (google.accessToken ?? '').trim().isEmpty)) {
      throw StateError('Identitas Google tidak valid.');
    }
    final auth = _testFirebase ?? FirebaseAuth.instance;
    final String idToken;
    try {
      final credential = await auth.signInWithCredential(
        GoogleAuthProvider.credential(
          accessToken: google.accessToken,
          idToken: google.idToken,
        ),
      );
      final user = credential.user;
      if (user == null ||
          user.uid.trim().isEmpty ||
          !user.emailVerified ||
          user.email?.trim().toLowerCase() !=
              account.email.trim().toLowerCase()) {
        throw StateError('Email Google belum terverifikasi.');
      }
      idToken = await user.getIdToken(true) ?? '';
      if (idToken.trim().isEmpty) throw StateError('Token tidak tersedia.');
    } on FirebaseAuthException catch (error) {
      if (error.code == 'web-context-cancelled' ||
          error.code == 'popup-closed-by-user') {
        return false;
      }
      rethrow;
    } finally {
      // Finish the temporary provider session before committing a REST login.
      await auth.signOut();
    }
    if (_api.sessionGeneration != generation) {
      throw StateError('Sesi telah berubah.');
    }
    final result = await _api.loginWithGoogle(
      idToken: idToken,
      email: account.email,
    );
    await requireSession(result, google: true);
    if (_api.sessionGeneration != generation + 1) {
      throw StateError('Sesi telah berubah.');
    }
    return true;
  }
}
