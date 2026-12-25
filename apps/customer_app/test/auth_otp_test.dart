import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/features/auth/data/email_otp_service.dart';
import 'package:rideon/features/auth/data/otp_delivery.dart';
import 'package:rideon/features/auth/data/wa_gateway_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = 'ayu+qa@example.test';
const _phone = '6281234567890';
const _reset = {
  'target': _email,
  'channel': 'EMAIL',
  'purpose': 'RESET_PASSWORD',
};
const _update = {
  'target': _phone,
  'channel': 'WHATSAPP',
  'purpose': 'UPDATE_CONTACT',
};
const _sent = {
  'success': true,
  'provider_used': 'simulated_local',
  'simulated': true,
  'simulated_code': '654321',
};
const _verified = {
  'success': true,
  'verified': true,
  'verification_token': 'qa-proof',
};
const _delivery = OtpDelivery(
  ' Ayu+QA@Example.test ',
  'EMAIL',
  'RESET_PASSWORD',
);

http.Response _reply(Map<String, dynamic> data, [int status = 200]) =>
    http.Response(jsonEncode(data), status);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = CustomerApiService();
  final calls = <http.Request>[];
  late http.Response response;
  final rejected = throwsA(isA<CustomerApiException>());
  Future<void> reset() => api.resetPassword(
    target: _email,
    channel: 'EMAIL',
    newPassword: 'test-only',
  );

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    response = _reply({..._reset, ..._sent});
    api.resetForTest(
      client: MockClient((request) async {
        calls.add(request);
        if (request.url.path == '/v1/auth/login') {
          return _reply({
            'token': 'session-a',
            'user': {'id': 'a'},
          });
        }
        if (request.url.path == '/v1/auth/me') {
          return _reply({
            'user': {'id': 'a', 'phone': _phone, 'phone_verified': true},
          });
        }
        return response;
      }),
    );
  });
  tearDown(() => api.resetForTest());

  test(
    'REST OTP is QA simulation only; no delivery claim or proof outside QA',
    () async {
      final result = await EmailOtpService().sendOtp(
        _email,
        purpose: 'RESET_PASSWORD',
      );
      expect(result.success, CustomerEnvironment.qa);
      expect(result.devOtp, CustomerEnvironment.qa ? '654321' : null);
      expect(
        result.message,
        CustomerEnvironment.qa
            ? 'Masukkan kode verifikasi untuk melanjutkan.'
            : null,
      );
      response = _reply({..._reset, ..._verified});
      expect(await _delivery.verify('654321'), CustomerEnvironment.qa);
      if (!CustomerEnvironment.qa) {
        await expectLater(reset(), rejected);
        expect(calls, isEmpty);
      }
    },
  );

  group('QA REST OTP', () {
    test(
      'rejects missing, noncanonical and crossed scopes on send AND verify',
      () async {
        for (final patch in <Map<String, dynamic>>[
          {'success': false},
          {'success': 'true'},
          {'error': 'rejected'},
          {'target': 'other@example.test'},
          {'target': 'Ayu+QA@example.test'},
          {'channel': 'WHATSAPP'},
          {'purpose': 'REGISTER'},
          {'purpose': 'UPDATE_CONTACT'},
          for (final field in ['target', 'channel', 'purpose', 'success'])
            {field: null},
        ]) {
          http.Response patched(Map<String, Object> base) => _reply(
            {..._reset, ...base, ...patch}
              ..removeWhere((_, value) => value == null),
          );
          response = patched(_sent);
          await expectLater(_delivery.send(), rejected, reason: '$patch');
          response = patched(_verified);
          expect(await _delivery.verify('654321'), isFalse, reason: '$patch');
          await expectLater(reset(), rejected);
        }
        expect(
          calls.every((r) => r.url.path.startsWith('/v1/auth/otp/')),
          isTrue,
        );
      },
    );

    test('simulation needs both markers and a six-digit string, never a sent message', () async {
      for (final patch in <Map<String, dynamic>>[
        {'simulated': null},
        {'simulated': false},
        {'provider_used': null},
        {'provider_used': 'unknown'},
        {'simulated_code': null},
        {'simulated_code': '12345'},
        {'simulated_code': '1234567'},
        {'simulated_code': '12345a'},
        {'simulated_code': 123456},
        {'simulated_code': null, 'devOtp': '123456'},
        {'simulated_code': null, 'code': '123456'},
        {'success': false},
        {'error': 'offline'},
      ]) {
        final body = {..._sent, 'message': 'terkirim', ...patch}
          ..removeWhere((_, value) => value == null);
        response = _reply({..._reset, ...body});
        final email = await EmailOtpService().sendOtp(
          _email,
          purpose: 'RESET_PASSWORD',
        );
        expect(email.success, isFalse, reason: '$patch');
        expect(email.message, isNull);
        expect(email.devOtp, isNull);
        response = _reply({..._update, 'purpose': 'REGISTER', ...body});
        final wa = await WaGatewayService().sendOtp('+62 812-3456-7890');
        expect(wa.success, isFalse, reason: '$patch');
        expect(wa.message, isNull);
        expect(wa.simulated, isFalse);
        expect(wa.simulatedCode, isNull);
      }
    });

    test('wrong, expired, throttled or malformed verification discards prior proof', () async {
      for (final failure in [
        _reply({..._reset, 'success': true, 'verification_token': 'proof'}),
        _reply({..._reset, ..._verified, 'verified': false}),
        for (final token in [null, '', '  ', 'a b', 123])
          _reply({..._reset, ..._verified, 'verification_token': token}),
        for (final status in [400, 429, 503])
          _reply({'error': 'OTP tidak valid'}, status),
      ]) {
        response = _reply({..._reset, ..._verified});
        expect(await _delivery.verify('654321'), isTrue);
        response = failure;
        final result = await EmailOtpService().verifyOtp(
          _email,
          '111111',
          purpose: 'RESET_PASSWORD',
        );
        expect(result.success, isFalse);
        expect(result.message, isNull);
        await expectLater(reset(), rejected);
      }
      expect(calls.any((r) => r.url.path.endsWith('reset-password')), isFalse);
    });

    test(
      'UPDATE_CONTACT requires owner, canonical WA scope and one-use proof',
      () async {
        final wa = WaGatewayService();
        const purpose = 'UPDATE_CONTACT';
        response = _reply({..._update, ..._sent});
        expect((await wa.sendOtp(_phone, purpose: purpose)).success, isFalse);
        expect(calls, isEmpty);
        await api.login('A', 'test');
        final sent = await wa.sendOtp('0812-3456-7890', purpose: purpose);
        expect(sent.success, isTrue);
        expect(sent.simulated, isTrue);
        expect(sent.simulatedCode, '654321');
        expect(sent.message, 'Masukkan kode verifikasi untuk melanjutkan.');
        for (final wrong in [
          '+$_phone',
          '6281234567891',
          'x$_phone',
          6281234567890,
        ]) {
          response = _reply({..._update, ..._verified, 'target': wrong});
          expect(
            await wa.verifyOtp('+$_phone', '654321', purpose: purpose),
            isFalse,
          );
          await expectLater(api.updateProfile(phone: _phone), rejected);
        }
        response = _reply({..._update, ..._verified});
        expect(
          await wa.verifyOtp('+$_phone', '654321', purpose: purpose),
          isTrue,
        );
        await expectLater(api.updateProfile(phone: '6281234567891'), rejected);
        await expectLater(api.updateProfile(phone: 'x$_phone'), rejected);
        await expectLater(
          api.registerCustomer(name: 'A', phone: _phone, password: 'test-only'),
          rejected,
        );
        await api.updateProfile(phone: '081234567890');
        await expectLater(api.updateProfile(phone: _phone), rejected);
        expect(calls.where((r) => r.method == 'PATCH'), hasLength(1));
        expect(jsonDecode(calls.last.body)['verification_token'], 'qa-proof');
        for (final request in calls.skip(1)) {
          expect(request.headers['authorization'], 'Bearer session-a');
        }
      },
    );

    test(
      'resend invalidates even an in-flight verification of the same scope',
      () async {
        final pending = Completer<http.Response>();
        final started = Completer<void>();
        api.resetForTest(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/verify')) {
              started.complete();
              return pending.future;
            }
            return _reply({..._reset, ..._sent});
          }),
        );
        final verifying = _delivery.verify('654321');
        await started.future;
        expect(
          await api.sendOtp(
            target: _email,
            channel: 'email',
            purpose: 'reset_password',
          ),
          contains('simulated_code'),
        );
        pending.complete(_reply({..._reset, ..._verified}));
        expect(await verifying, isFalse);
        await expectLater(reset(), rejected);
      },
    );

    test('late UPDATE_CONTACT proof cannot follow a session change', () async {
      await api.login('A', 'test');
      final pending = Completer<http.Response>();
      final started = Completer<void>();
      api.clientOverride = MockClient((request) async {
        if (request.url.path == '/v1/auth/otp/verify') {
          started.complete();
          return pending.future;
        }
        return _reply({
          'token': 'session-b',
          'user': {'id': 'b'},
        });
      });
      final verifying = WaGatewayService().verifyOtp(
        _phone,
        '654321',
        purpose: 'UPDATE_CONTACT',
      );
      await started.future;
      await api.login('B', 'test');
      pending.complete(_reply({..._update, ..._verified}));
      expect(await verifying, isFalse);
      await expectLater(api.updateProfile(phone: _phone), rejected);
      expect(await api.getToken(), 'session-b');
    });

    test('failed resend and bad code cannot leave a reusable proof', () async {
      response = _reply({..._reset, ..._verified});
      expect(await _delivery.verify('654321'), isTrue);
      response = _reply({'error': 'offline'}, 503);
      await expectLater(_delivery.send(), rejected);
      await expectLater(reset(), rejected);
      response = _reply({..._reset, ..._verified});
      expect(await _delivery.verify('654321'), isTrue);
      expect(await _delivery.verify('12345x'), isFalse);
      await expectLater(reset(), rejected);
      expect(calls, hasLength(3));
    });
  }, skip: !CustomerEnvironment.qa);
}
