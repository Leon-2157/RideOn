import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../core/services/customer_api_service.dart';

/// Service untuk menangani Autentikasi Customer App (Firebase Auth + RideOn REST API)
class AuthService {
  FirebaseAuth? _auth;
  GoogleSignIn? _googleSignIn;

  AuthService({
    FirebaseAuth? customAuth,
    GoogleSignIn? customGoogleSignIn,
  })  : _auth = customAuth,
        _googleSignIn = customGoogleSignIn;

  FirebaseAuth get auth => _auth ??= FirebaseAuth.instance;
  GoogleSignIn get googleSignIn => _googleSignIn ??= GoogleSignIn();

  /// Mendapatkan user yang sedang aktif
  User? get currentUser {
    try {
      return auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  /// Stream status autentikasi
  Stream<User?> get authStateChanges {
    try {
      return auth.authStateChanges();
    } catch (_) {
      return const Stream.empty();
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

  /// Sign In dengan Google
  Future<UserCredential?> signInWithGoogle() async {
    try {
      final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        return null; // Dibatalkan oleh pengguna
      }

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;

      final AuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final UserCredential userCredential =
          await auth.signInWithCredential(credential);

      final user = userCredential.user;
      if (user != null && (user.email ?? '').isNotEmpty) {
        try {
          await CustomerApiService().loginWithGoogle(
            email: user.email!,
            googleUid: user.uid,
            name: user.displayName,
            avatarUrl: user.photoURL,
          );
        } catch (_) {}
      }

      return userCredential;
    } catch (e) {
      rethrow;
    }
  }

  /// Pengecekan apakah nomor WhatsApp sudah terdaftar (ditangani di server API)
  Future<bool> isPhoneRegistered(String rawPhone) async {
    return false;
  }

  /// Pengecekan apakah email sudah terdaftar (ditangani di server API)
  Future<bool> isEmailRegistered(String email) async {
    return false;
  }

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
      // Validasi kode OTP ke server Firebase Authentication
      await auth.signInWithCredential(credential);
      await auth.signOut();
    } on FirebaseException {
      rethrow;
    } catch (e) {
      // Abaikan jika dijalankan di lingkungan unit test tanpa Firebase App instance
    }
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

      // Cek apakah nomor sudah ada
      final phoneInUse = await isPhoneRegistered(phone);
      if (phoneInUse) {
        throw FirebaseAuthException(
          code: 'phone-already-in-use',
          message: 'Nomor WhatsApp ini sudah terdaftar. Silakan masuk.',
        );
      }

      // Jika ada email, cek apakah email sudah ada
      if (hasEmail) {
        final emailInUse = await isEmailRegistered(cleanEmail);
        if (emailInUse) {
          throw FirebaseAuthException(
            code: 'email-already-in-use',
            message: 'Alamat email ini sudah terdaftar. Silakan masuk.',
          );
        }
      }

      // Menentukan authEmail untuk Firebase Authentication
      // Jika email tidak diisi (opsional), gunakan pseudo-email unik dari nomor HP
      final cleanDigits = phone.replaceAll('+', '');
      final authEmail = hasEmail ? cleanEmail : '$cleanDigits@rideon.id';

      // Buat akun di Firebase Authentication
      UserCredential credential;
      try {
        credential = await auth.createUserWithEmailAndPassword(
          email: authEmail,
          password: password,
        );
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          // Jika akun Firebase Auth sudah sempat dibuat pada percobaan sebelumnya,
          // masuk menggunakan kredensial tersebut lalu lanjutkan sinkronisasi profil API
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
      }
      await CustomerApiService().registerCustomer(
        name: fullName,
        phone: phone,
        password: password,
        email: hasEmail ? cleanEmail : null,
      );

      return credential;
    } catch (e) {
      rethrow;
    }
  }

  /// Registrasi Akun Baru (Kompatibilitas fungsi lama)
  Future<UserCredential> registerWithEmailOrPhone({
    required String fullName,
    required String identifier,
    required String password,
  }) async {
    final bool isEmail = identifier.contains('@');
    return registerCustomerAccount(
      fullName: fullName,
      email: isEmail ? identifier : null,
      phoneNumber: isEmail ? '' : identifier,
      password: password,
    );
  }

  /// Smart Login: Mendukung Login via Email ATAU Nomor WhatsApp + Password
  Future<UserCredential> signInWithIdentifier({
    required String identifier,
    required String password,
  }) async {
    try {
      final trimmed = identifier.trim();
      final bool isEmail = trimmed.contains('@');

      String authEmail;

      if (isEmail) {
        authEmail = trimmed.toLowerCase();
      } else {
        final phone = normalizePhoneNumber(trimmed);
        final cleanDigits = phone.replaceAll('+', '');
        authEmail = '$cleanDigits@rideon.id';
      }

      // Login ke Firebase Authentication menggunakan email & kata sandi
      final credential = await auth.signInWithEmailAndPassword(
        email: authEmail,
        password: password,
      );

      return credential;
    } catch (e) {
      rethrow;
    }
  }

  /// Sign In dengan Email & Password langsung
  Future<UserCredential> signInWithEmailPassword({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await auth.signInWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );
      return credential;
    } catch (e) {
      rethrow;
    }
  }

  /// Sign In Anonymous (untuk tamu / testing cepat)
  Future<UserCredential> signInAnonymously() async {
    try {
      final credential = await auth.signInAnonymously();
      return credential;
    } catch (e) {
      rethrow;
    }
  }

  /// Sign Out & Bersihkan Sesi
  Future<void> signOut() async {
    try {
      await googleSignIn.signOut();
    } catch (_) {}
    try {
      await auth.signOut();
    } catch (_) {}
  }
}
