import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../core/services/customer_push_service.dart';

/// Service untuk menangani Autentikasi Firebase pada Customer App.
class AuthService {
  FirebaseAuth? _auth;
  GoogleSignIn? _googleSignIn;

  AuthService({
    FirebaseAuth? customAuth,
    GoogleSignIn? customGoogleSignIn,
  })  : _auth = customAuth,
        _googleSignIn = customGoogleSignIn;

  static const String _webClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  FirebaseAuth get auth => _auth ??= FirebaseAuth.instance;
  GoogleSignIn get googleSignIn => _googleSignIn ??= GoogleSignIn(
        serverClientId: _webClientId.isNotEmpty ? _webClientId : null,
      );

  /// Mendapatkan user yang sedang aktif
  User? get currentUser {
    try {
      return auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  /// Helper untuk menormalkan nomor telepon (misal: 0812... -> +62812...)
  String normalizePhoneNumber(String phone) {
    String clean = phone.trim().replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.startsWith('0')) {
      clean = '+62${clean.substring(1)}';
    } else if (clean.startsWith('62')) {
      clean = '+$clean';
    }
    return clean;
  }

  /// Token ID Google terbaru hasil `signInWithGoogle()` untuk verifikasi backend.
  String? lastGoogleIdToken;

  /// Sign In dengan Google
  Future<UserCredential?> signInWithGoogle() async {
    try {
      final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        return null;
      }

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      lastGoogleIdToken = googleAuth.idToken;

      final AuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final UserCredential userCredential =
          await auth.signInWithCredential(credential);

      if (userCredential.user != null) {
        CustomerPushService.instance.initAndSync();
      }

      return userCredential;
    } catch (e) {
      rethrow;
    }
  }

  /// Pengecekan apakah nomor WhatsApp sudah terdaftar (delegated ke backend REST API saat register)
  Future<bool> isPhoneRegistered(String rawPhone) async => false;

  /// Pengecekan apakah email sudah terdaftar (delegated ke backend REST API saat register)
  Future<bool> isEmailRegistered(String email) async => false;

  /// Mengirim kode OTP verifikasi ke Nomor Telepon / WhatsApp
  Future<void> sendPhoneOtp({
    required String phoneNumber,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(FirebaseAuthException error) onVerificationFailed,
    required void Function(PhoneAuthCredential credential) onVerificationCompleted,
    int? resendToken,
  }) async {
    final normalized = normalizePhoneNumber(phoneNumber);
    await auth.verifyPhoneNumber(
      phoneNumber: normalized,
      verificationCompleted: onVerificationCompleted,
      verificationFailed: onVerificationFailed,
      codeSent: onCodeSent,
      codeAutoRetrievalTimeout: (verificationId) {},
      forceResendingToken: resendToken,
      timeout: const Duration(seconds: 60),
    );
  }

  /// Verifikasi kode 6 digit OTP Phone Auth
  Future<PhoneAuthCredential> verifyPhoneOtpCode({
    required String verificationId,
    required String smsCode,
  }) async {
    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    try {
      await auth.signInWithCredential(credential);
      await auth.signOut();
    } on FirebaseException {
      rethrow;
    } catch (_) {}
    return credential;
  }

  /// Registrasi Akun Customer Baru (Nama, Email Opsional, No. WhatsApp, Kata Sandi)
  Future<UserCredential> registerCustomerAccount({
    required String fullName,
    String? email,
    required String phoneNumber,
    required String password,
  }) async {
    try {
      final phone = normalizePhoneNumber(phoneNumber);
      final hasEmail = email != null && email.trim().isNotEmpty;
      final cleanEmail = hasEmail ? email.trim().toLowerCase() : '';
      final cleanDigits = phone.replaceAll('+', '');
      final authEmail = hasEmail ? cleanEmail : '$cleanDigits@rideon.id';

      UserCredential credential;
      try {
        credential = await auth.createUserWithEmailAndPassword(
          email: authEmail,
          password: password,
        );
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          credential = await auth.signInWithEmailAndPassword(
            email: authEmail,
            password: password,
          );
        } else {
          rethrow;
        }
      }

      final User? user = credential.user;
      if (user != null) {
        await user.updateDisplayName(fullName);
        CustomerPushService.instance.initAndSync();
      }

      return credential;
    } catch (e) {
      rethrow;
    }
  }
}
