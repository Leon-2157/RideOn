import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/features/auth/data/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = 'ayu@example.test';
const _profile = {
  'id': 'A',
  'name': 'Ayu',
  'role': 'CUSTOMER',
  'status': 'ACTIVE',
  'email': _email,
  'phone': '6281234567890',
  'email_verified': true,
  'phone_verified': true,
  'terms_version': 'qa-1',
  'privacy_version': 'qa-1',
};
const _session = {'token': 'rest-session', 'user': _profile};
http.Response _sessionB() =>
    http.Response('{"token":"session-b","user":{"id":"B"}}', 200);

class _Picker extends Fake implements GoogleSignIn {
  Future<GoogleSignInAccount?> Function() pick = () async => _Account();
  @override
  Future<GoogleSignInAccount?> signIn() => pick();
}

class _Account extends Fake implements GoogleSignInAccount {
  _Account({this.email = 'Ayu@Example.test', this.token = 'google-id'});
  @override
  final String email;
  final String? token;
  @override
  Future<GoogleSignInAuthentication> get authentication async => _Tokens(token);
}

class _Tokens extends Fake implements GoogleSignInAuthentication {
  _Tokens(this.idToken);
  @override
  final String? idToken;
  @override
  String? get accessToken => null;
}

class _User extends Fake implements User {
  _User({
    this.uid = 'firebase-uid',
    this.email = _email,
    this.emailVerified = true,
    this.token = 'firebase-id',
  });
  @override
  final String uid;
  @override
  final String? email;
  @override
  final bool emailVerified;
  final String? token;
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    expect(forceRefresh, isTrue);
    return token;
  }
}

class _Credential extends Fake implements UserCredential {
  _Credential(this.user);
  @override
  final User? user;
}

class _Firebase extends Fake implements FirebaseAuth {
  User? user = _User();
  FirebaseAuthException? failure;
  int signedIn = 0;
  int signedOut = 0;
  Future<void> Function()? onSignOut;

  @override
  Future<UserCredential> signInWithCredential(AuthCredential credential) async {
    signedIn++;
    if (failure != null) throw failure!;
    return _Credential(user);
  }

  @override
  Future<void> signOut() async {
    signedOut++;
    await onSignOut?.call();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = CustomerApiService();
  final requests = <http.Request>[];
  final rejected = throwsA(isA<CustomerApiException>());
  late _Picker picker;
  late _Firebase firebase;
  late AuthService auth;
  late MockClient client;
  late http.Response response;
  Future<void> exchange({
    String email = _email,
    String token = 'firebase-id',
  }) async {
    await api.loginWithGoogle(email: email, idToken: token);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    picker = _Picker();
    firebase = _Firebase();
    auth = AuthService.forGoogleTest(google: picker, firebase: firebase);
    requests.clear();
    response = http.Response(jsonEncode(_session), 200);
    client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/auth/login') {
        return _sessionB();
      }
      return response;
    });
    api.resetForTest(client: client);
  });
  tearDown(() => api.resetForTest());

  test(
    'provider stays disabled, synthetic exchange requires QA AND injected REST',
    () async {
      await expectLater(AuthService().signInWithGoogle(), throwsStateError);
      if (!CustomerEnvironment.qa) {
        await expectLater(auth.signInWithGoogle(), throwsStateError);
        await expectLater(exchange(), rejected);
      }
      api.resetForTest();
      await expectLater(auth.signInWithGoogle(), throwsStateError);
      await expectLater(exchange(), rejected);
      expect(firebase.signedIn, 0);
      expect(requests, isEmpty);
    },
  );

  group('Synthetic Google login', () {
    test(
      'picker cancellation is not a provider error and never reaches REST',
      () async {
        picker.pick = () async => null;
        expect(await auth.signInWithGoogle(), isFalse);
        picker.pick = () async =>
            throw PlatformException(code: GoogleSignIn.kSignInCanceledError);
        expect(await auth.signInWithGoogle(), isFalse);
        picker.pick = () async =>
            throw PlatformException(code: 'network_error');
        await expectLater(
          auth.signInWithGoogle(),
          throwsA(isA<PlatformException>()),
        );
        expect(firebase.signedIn, 0);
        expect(requests, isEmpty);
        expect(api.hasSession, isFalse);
      },
    );

    test('Firebase cancel, invalid credentials, identity or ID token do not exchange', () async {
      picker.pick = () async => _Account(email: 'bad-email');
      await expectLater(auth.signInWithGoogle(), throwsStateError);
      picker.pick = () async => _Account(token: null);
      await expectLater(auth.signInWithGoogle(), throwsStateError);
      expect(firebase.signedIn, 0);
      picker.pick = () async => _Account();
      firebase.failure = FirebaseAuthException(code: 'web-context-cancelled');
      expect(await auth.signInWithGoogle(), isFalse);
      firebase.failure = FirebaseAuthException(code: 'invalid-credential');
      await expectLater(
        auth.signInWithGoogle(),
        throwsA(isA<FirebaseAuthException>()),
      );
      firebase.failure = null;
      for (final invalid in [
        null,
        _User(uid: ''),
        _User(emailVerified: false),
        _User(email: null),
        _User(email: 'other@example.test'),
        _User(token: null),
        _User(token: '  '),
      ]) {
        firebase.user = invalid;
        await expectLater(auth.signInWithGoogle(), throwsStateError);
      }
      expect(firebase.signedOut, firebase.signedIn);
      expect(requests, isEmpty);
      expect(api.hasSession, isFalse);
    });

    test(
      'only the Firebase ID token is exchanged; REST owner survives restart',
      () async {
        expect(await auth.signInWithGoogle(), isTrue);
        expect(firebase.signedOut, 1);
        final request = requests.single;
        expect(request.url.path, '/v1/auth/google');
        expect(request.headers['authorization'], isNull);
        expect(jsonDecode(request.body), {
          'id_token': 'firebase-id',
          'role': 'CUSTOMER',
        });
        api.resetForTest(client: client);
        await api.restoreSession();
        expect(api.cachedUserId, 'A');
        expect(await api.getToken(), 'rest-session');
      },
    );

    test('missing ID token or invalid email never reach REST', () async {
      for (final token in ['', '  ', 'x\ny']) {
        await expectLater(exchange(token: token), rejected);
      }
      await expectLater(exchange(email: 'not-an-email'), rejected);
      expect(requests, isEmpty);
    });

    test('malformed REST session cannot use default fields or provider credentials', () async {
      for (final bad in [
        {'user': _profile},
        {'token': 'rest-session'},
        for (final token in [123, '  ', 'firebase-id', 'not a token'])
          {..._session, 'token': token},
        {..._session, 'success': false},
        {..._session, 'error': 'rejected'},
        for (final key in _profile.keys)
          {
            ..._session,
            'user': {..._profile}..remove(key),
          },
        for (final patch in [
          {'id': 1},
          {'name': ' '},
          {'email': 'other@example.test'},
          {'phone': '0812'},
          {'phone': 6281234567890},
          {'role': 'DRIVER'},
          {'status': 'BLOCKED'},
          {'email_verified': false},
          {'phone_verified': false},
          {'terms_version': 'qa-2'},
          {'privacy_version': 'qa-1 '},
        ])
          {
            ..._session,
            'user': {..._profile, ...patch},
          },
      ]) {
        response = http.Response(jsonEncode(bad), 200);
        await expectLater(exchange(), rejected, reason: '$bad');
        expect(api.hasSession, isFalse);
      }
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(CustomerApiService.sessionKey), isFalse);
    });

    test('provider cleanup failure cannot commit a new REST login', () async {
      firebase.onSignOut = () async => throw StateError('signOut failed');
      await expectLater(auth.signInWithGoogle(), throwsStateError);
      expect(firebase.signedOut, 1);
      expect(requests, isEmpty);
      expect(api.hasSession, isFalse);
    });

    test(
      'token rejection and unavailable verifier do not replace current user',
      () async {
        await api.login('B', 'test');
        for (final status in [401, 403, 503]) {
          response = http.Response('{"error":"rejected"}', status);
          await expectLater(auth.signInWithGoogle(), rejected);
          expect(await api.getToken(), 'session-b');
          expect(requests.last.headers['authorization'], isNull);
        }
        expect(firebase.signedOut, 3);
      },
    );

    test('session change while signing out stops the exchange', () async {
      firebase.onSignOut = () async {
        await api.login('B', 'test');
      };
      await expectLater(auth.signInWithGoogle(), throwsStateError);
      expect(requests.single.url.path, '/v1/auth/login');
      expect(await api.getToken(), 'session-b');
    });

    test('late Google response cannot install A over B', () async {
      final pending = Completer<http.Response>();
      final started = Completer<void>();
      api.resetForTest(
        client: MockClient((request) async {
          if (request.url.path == '/v1/auth/google') {
            started.complete();
            return pending.future;
          }
          return _sessionB();
        }),
      );
      final stale = expectLater(auth.signInWithGoogle(), rejected);
      await started.future;
      await api.login('B', 'test');
      pending.complete(response);
      await stale;
      expect(await api.getToken(), 'session-b');
      expect(api.cachedUserId, 'B');
    });
  }, skip: !CustomerEnvironment.qa);
}
