import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/chat/presentation/pages/chat_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final api = CustomerApiService();
  late Future<http.Response> Function(http.Request) tickets;
  late Future<http.Response> Function(http.Request) assistant;

  http.Response history(String owner) => http.Response(
    jsonEncode({
      'support_tickets': [
        {
          'id': 'number-$owner',
          'channel': 'IN_APP',
          'user_id': owner,
          'body': 'Kendala $owner',
          'status': 'RESOLVED',
          'admin_reply': 'Jawaban $owner',
        },
      ],
    }),
    200,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    assistant = (_) async => http.Response('{}', 503);
    tickets = (_) async => http.Response('{}', 503);
    api.resetForTest(
      client: MockClient((request) async {
        if (request.url.path == '/v1/auth/login') {
          final id = jsonDecode(request.body)['identifier'];
          return http.Response(
            jsonEncode({
              'token': 'jwt-$id',
              'user': {
                'id': id,
                'name': id,
                'role': 'CUSTOMER',
                'status': 'ACTIVE',
              },
            }),
            200,
          );
        }
        if (request.url.path == '/ai/chat') return assistant(request);
        if (request.url.path == '/v1/support-tickets') return tickets(request);
        return http.Response('{}', 404);
      }),
    );
  });
  tearDown(() => api.resetForTest());

  test('Tamu dan akun lain tidak dapat membaca isi tiket A', () async {
    tickets = (_) async => history('A');
    await expectLater(
      api.getSupportTickets(),
      throwsA(isA<CustomerApiException>()),
    );
    await api.login('B', 'test');
    await expectLater(
      api.getSupportTickets(),
      throwsA(isA<CustomerApiException>()),
    );
  });

  test('401 untuk sesi aktif mengakhiri akses tiket', () async {
    await api.login('A', 'test');
    tickets = (_) async => http.Response('{}', 401);
    await expectLater(
      api.getSupportTickets(),
      throwsA(isA<CustomerApiException>()),
    );
    expect(api.hasSession, isFalse);
  });

  test('POST tanpa nomor tiket bukan konfirmasi berhasil', () async {
    await api.login('A', 'test');
    tickets = (_) async => http.Response('{}', 201);
    await expectLater(
      api.createSupportTicket(subject: 'QA', bodyText: 'Kendala A'),
      throwsA(isA<CustomerApiException>()),
    );
  });

  for (final code in [200, 401]) {
    test('Respons $code tertunda dari A tidak mengubah sesi B', () async {
      final started = Completer<void>();
      final response = Completer<http.Response>();
      tickets = (_) {
        started.complete();
        return response.future;
      };
      await api.login('A', 'test');
      final old = expectLater(
        api.getSupportTickets(),
        throwsA(isA<CustomerApiException>()),
      );
      await started.future;
      await api.logout();
      await api.login('B', 'test');
      response.complete(code == 200 ? history('A') : http.Response('{}', code));
      await old;
      expect(api.hasSession, isTrue);
      expect(api.cachedUserId, 'B');
    });
  }

  testWidgets(
    'Simulasi, provenance lama, dan balasan kosong tidak ditampilkan',
    (tester) async {
      Map<String, dynamic> ai = {
        'origin': 'PROVIDER',
        'simulated': true,
        'reply': 'Laporan palsu tercatat',
      };
      final requests = <Map<String, dynamic>>[];
      assistant = (request) async {
        requests.add(jsonDecode(request.body) as Map<String, dynamic>);
        expect(request.headers['Authorization'], 'Bearer jwt-A');
        return http.Response(
          jsonEncode(ai),
          200,
          headers: {'content-type': 'application/json'},
        );
      };
      await api.login('A', 'test');
      await tester.pumpWidget(
        const MaterialApp(home: ChatScreen(isCustomerService: true)),
      );
      Future<void> ask() async {
        await tester.tap(find.widgetWithText(ActionChip, 'Kendala Pesanan'));
        await tester.pumpAndSettle();
      }

      await ask();
      expect(find.text('Laporan palsu tercatat'), findsNothing);
      expect(find.textContaining('Asisten AI tidak tersedia'), findsOneWidget);
      ai = {'simulated': false, 'reply': 'Balasan lama tanpa asal'};
      await ask();
      expect(find.text('Balasan lama tanpa asal'), findsNothing);
      expect(find.textContaining('Asisten AI tidak tersedia'), findsOneWidget);
      ai = {
        'origin': 'PROVIDER',
        'simulated': false,
        'reply': '   ',
        'message': 'Cadangan yang tidak sah',
      };
      await ask();
      expect(find.text('Cadangan yang tidak sah'), findsNothing);
      expect(find.textContaining('Asisten AI tidak tersedia'), findsOneWidget);
      ai = {
        'origin': 'PROVIDER',
        'simulated': false,
        'reply': 'Panduan dari model',
      };
      await ask();
      expect(find.text('Panduan dari model'), findsOneWidget);
      expect(find.text('Asisten AI'), findsOneWidget);
      expect(find.textContaining('Asisten AI tidak tersedia'), findsNothing);
      expect(
        requests,
        List.filled(4, {
          'app_role': 'CUSTOMER',
          'session_id': 'cs_A',
          'message': 'Kendala Pesanan',
          'real_only': true,
        }),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Tiket dari draf tidak mengirim isi ke AI dan butuh nomor nyata',
    (tester) async {
      var aiCalls = 0;
      var ticketCalls = 0;
      assistant = (_) async {
        aiCalls++;
        return http.Response('{}', 503);
      };
      tickets = (request) async {
        ticketCalls++;
        expect(request.method, 'POST');
        expect(jsonDecode(request.body), {
          'subject': 'Bantuan CS In-App',
          'body': 'Kendala privat',
        });
        return http.Response('{}', 201);
      };
      await api.login('A', 'test');
      await tester.pumpWidget(
        const MaterialApp(home: ChatScreen(isCustomerService: true)),
      );
      await tester.enterText(find.byType(TextField), 'Kendala privat');
      await tester.tap(find.text('Buat tiket bantuan'));
      await tester.pumpAndSettle();
      expect(ticketCalls, 1);
      expect(aiCalls, 0);
      expect(find.textContaining('Tiket belum terkonfirmasi'), findsOneWidget);
      expect(find.textContaining('tersimpan'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Nomor, status dan balasan di chat CS hanya untuk sesi aktif', (
    tester,
  ) async {
    Map<String, dynamic>? posted;
    var offline = true;
    tickets = (request) async {
      if (request.method == 'POST') {
        posted = jsonDecode(request.body);
        return http.Response('{"id":"number-A","status":"OPEN"}', 201);
      }
      if (offline) return http.Response('{}', 503);
      return history(request.headers['Authorization']!.split('-').last);
    };
    await api.login('A', 'test');
    await tester.pumpWidget(
      const MaterialApp(home: ChatScreen(isCustomerService: true)),
    );
    await tester.tap(find.text('Kendala Pesanan').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Asisten AI tidak tersedia'), findsOneWidget);
    expect(find.textContaining('tersimpan'), findsNothing);
    expect(posted, isNull);
    await tester.tap(find.byKey(const ValueKey('btn_escalate_cs_ticket')));
    await tester.pumpAndSettle();
    expect(posted, {'subject': 'Bantuan CS In-App', 'body': 'Kendala Pesanan'});
    expect(
      find.textContaining('Tiket #number-A tersimpan (Terbuka)'),
      findsOneWidget,
    );
    await tester.tap(find.text('Tiket saya'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gagal memuat tiket'), findsOneWidget);
    offline = false;
    await tester.tap(find.byTooltip('Muat ulang tiket'));
    await tester.pumpAndSettle();
    expect(find.text('Selesai'), findsOneWidget);
    expect(find.text('Balasan admin: Jawaban A'), findsOneWidget);
    await api.logout();
    await tester.pumpAndSettle();
    expect(find.textContaining('Jawaban A'), findsNothing);
    await api.login('B', 'test');
    await tester.pumpAndSettle();
    expect(find.textContaining('number-A'), findsNothing);
    await tester.tap(find.text('Tiket saya'));
    await tester.pumpAndSettle();
    expect(find.text('Balasan admin: Jawaban B'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
