import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/order_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/features/aktivitas/presentation/pages/aktivitas_screen.dart';
import 'package:rideon/features/main/presentation/pages/main_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'payment_qa_fixture.dart';

http.Response reply(Object data, [int code = 200]) =>
    http.Response(jsonEncode(data), code);

Map<String, dynamic> order({
  String id = 'ord-1',
  String owner = 'A',
  String key = 'remote',
  String status = 'SEARCHING_DRIVER',
  int version = 1,
}) => {
  'id': id,
  'order_version': version,
  'customer_id': owner,
  'idempotency_key': key,
  'status': status,
  'service_type': 'RIDE_MOTOR',
  'order_code': 'RDN-$id',
  'pickup_address': 'Pickup',
  'dropoff_address': 'Destination',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = CustomerApiService();
  final failure = throwsA(isA<CustomerApiException>());
  late MockClient client;
  late SharedPreferences prefs;
  late Future<http.Response> Function(http.Request) respond;
  final posts = <String>[];
  final queries = <Map<String, String>>[];
  final patches = <String>[];
  final journalAtPost = <String>[];
  final details = <String>[];

  Future<CustomerOrder> create([String destination = 'private destination']) =>
      api.createOrder(
        serviceType: 'RIDE_MOTOR',
        paymentMethod: 'CASH',
        expectedTotal: 10000,
        pickupAddress: 'private pickup',
        dropoffAddress: destination,
      );
  Future<void> restart() async {
    api.resetForTest(client: client);
    await api.restoreSession();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    posts.clear();
    queries.clear();
    patches.clear();
    journalAtPost.clear();
    details.clear();
    client = MockClient((req) async {
      final path = req.url.path;
      if (path == '/v1/health') return reply(qaFinanceHealth);
      if (path == '/v1/orders/capabilities') {
        expect(req.method, 'GET');
        expect(req.headers['authorization'], isNull);
        return reply(qaCheckoutCapabilities(cash: false, qris: false));
      }
      if (path == '/v1/auth/login') {
        final owner = jsonDecode(req.body)['identifier'];
        return reply({
          'token': 'test-$owner',
          'user': {'id': owner, 'name': owner},
        });
      }
      if (path == '/v1/auth/me') {
        return reply({
          'user': {'id': 'A', 'name': 'A'},
        });
      }
      if (path == '/v1/orders' && req.method == 'POST') {
        posts.add(jsonDecode(req.body)['idempotency_key'] as String);
        journalAtPost.add(
          prefs
              .getKeys()
              .where((k) => k != CustomerApiService.sessionKey)
              .map((k) => '$k=${prefs.get(k)}')
              .join(),
        );
      } else if (path == '/v1/orders') {
        queries.add(req.url.queryParameters);
      } else if (path.startsWith('/v1/orders/') && req.method == 'PATCH') {
        patches.add(path);
      } else if (path.startsWith('/v1/orders/')) {
        details.add(path);
      } else {
        return reply({});
      }
      return respond(req);
    });
    api.resetForTest(client: client);
    await api.login('A', 'test');
  });
  tearDown(() => api.resetForTest());

  test(
    'QA-05: approve once, recover a dropped response and reject stale approval',
    () async {
      var approved = false;
      var submissions = 0;
      respond = (req) async {
        if (req.method == 'POST') {
          submissions++;
          expect(req.url.path, '/v1/orders/ord-1/approve-receipt');
          expect(jsonDecode(req.body), {
            'order_version': 4,
            'proposed_total': 10000,
          });
          approved = true;
          throw http.ClientException('response lost');
        }
        return reply({
          ...order(version: approved ? 5 : 4, status: 'DRIVER_AT_PICKUP'),
          'service_type': 'FLEX_SEND',
          'payment_method': 'CASH',
          'payment_status': 'UNPAID',
          'actual_reported': true,
          'talangan_actual_amount': 0,
          'parking_fee': 0,
          'receipt_status': approved ? 'CONFIRMED' : 'PENDING_APPROVAL',
          'total_customer_pay': approved ? 10000 : 25000,
          if (!approved) 'proposed_total': 10000,
          'shopping_locations': [
            {'name': 'QA', 'lat': 5, 'lng': 97},
          ],
          'items': [
            {
              'item_name': 'Jeruk',
              'unit': 'kg',
              'qty': 1,
              'unit_price': 15000,
              'location_index': 0,
            },
          ],
          'receipts': [
            {
              'location_index': 0,
              'actual_amount': 0,
              'parking_fee': 0,
              'notes': 'Tidak tersedia',
            },
          ],
        });
      };
      final pending = await api.getOrder('ord-1');
      expect(api.canApproveReceipt(pending), isTrue);
      final result = await api.approveReceipt(pending);
      expect(result.receiptStatus, 'CONFIRMED');
      expect(result.totalCustomerPay, 10000);
      await expectLater(api.approveReceipt(pending), failure);
      expect(submissions, 1);
    },
  );

  test(
    'QA-05: rejection offline, safe retry, restart and same-price revision',
    () async {
      var version = 4;
      var status = 'PENDING_APPROVAL';
      var offline = false;
      var rejectPosts = 0;
      var approvals = 0;
      final row = <String, dynamic>{
        'location_index': 0,
        'actual_amount': 0,
        'parking_fee': 0,
        'notes': 'Barang kosong',
      };
      Map<String, dynamic> snapshot() => {
        ...order(version: version, status: 'DRIVER_AT_PICKUP'),
        'service_type': 'FLEX_SEND',
        'payment_method': 'CASH',
        'payment_status': 'UNPAID',
        'actual_reported': true,
        'talangan_actual_amount': 0,
        'parking_fee': 0,
        'receipt_status': status,
        'total_customer_pay': status == 'CONFIRMED' ? 10000 : 25000,
        if (status != 'CONFIRMED') 'proposed_total': 10000,
        'shopping_locations': [
          {'name': 'QA', 'lat': 5, 'lng': 97},
        ],
        'items': [
          {
            'item_name': 'Jeruk',
            'unit': 'kg',
            'qty': 1,
            'unit_price': 15000,
            'location_index': 0,
          },
        ],
        'receipts': [
          if (version < 6) row else {...row, 'notes': ''},
        ],
        if (version >= 6)
          'receipt_history': [
            {...row, 'rejected_version': 5, 'rejected_total': 10000},
          ],
      };
      final requests = <String>[];
      respond = (req) async {
        if (req.method == 'POST') {
          requests.add(req.url.path);
          expect(jsonDecode(req.body), {
            'order_version': version,
            'proposed_total': 10000,
          });
          if (req.url.path.endsWith('/escalate-receipt')) {
            return reply({
              'id': 'ord-1',
              'order_version': version,
              'ticket_id': 'qa-ticket',
            });
          }
          if (req.url.path.endsWith('/reject-receipt')) {
            rejectPosts++;
            if (!offline) {
              status = 'REJECTED';
              version++;
            }
            throw http.ClientException('disconnect');
          }
          approvals++;
          status = 'CONFIRMED';
          version++;
          return reply({});
        }
        if (offline) throw http.ClientException('offline');
        if (req.url.path == '/v1/orders') {
          return reply({
            'orders': [snapshot()],
          });
        }
        return reply(snapshot());
      };
      final pending = (await api.recoverActiveOrder())!;
      final changed = CustomerOrder.fromJson({
        ...snapshot(),
        'receipts': [
          {...row, 'notes': 'different'},
        ],
      });
      await expectLater(api.approveReceipt(changed), failure);
      await expectLater(
        api.rejectReceipt(
          CustomerOrder.fromJson({...snapshot(), 'order_version': 3}),
        ),
        failure,
      );
      expect(requests, isEmpty);
      offline = true;
      await expectLater(api.rejectReceipt(pending), failure);
      expect(rejectPosts, 1);
      offline = false;
      final recovered = await api.getOrder(pending.id);
      expect(recovered.pendingReceipt, isTrue);
      final rejecting = api.rejectReceipt(recovered);
      await expectLater(api.approveReceipt(recovered), failure);
      final rejected = await rejecting;
      expect(rejected.rejectedReceipt, isTrue);
      expect(rejected.totalCustomerPay, 25000);
      expect(rejectPosts, 2);
      await restart();
      final restored = (await api.recoverActiveOrder())!;
      expect(restored.rejectedReceipt, isTrue);
      expect(
        CustomerOrder.fromJson({
          ...snapshot(),
          'order_version': 6,
          'receipt_status': 'CONFIRMED',
          'total_customer_pay': 10000,
          'proposed_total': null,
        }).supersedes(restored),
        isFalse,
      );
      await expectLater(api.approveReceipt(restored), failure);
      await expectLater(api.rejectReceipt(restored), failure);
      await api.escalateReceipt(restored);
      expect(requests.last, '/v1/orders/ord-1/escalate-receipt');
      status = 'PENDING_APPROVAL';
      version = 6;
      final revised = await api.getOrder(pending.id);
      expect(revised.receiptHistory.single.rejectedVersion, 5);
      expect(revised.receipts.single.notes, isEmpty);
      await expectLater(api.approveReceipt(pending), failure);
      await expectLater(api.rejectReceipt(pending), failure);
      expect(approvals, 0);
      final approving = api.approveReceipt(revised);
      await expectLater(api.approveReceipt(revised), failure);
      final confirmed = await approving;
      expect(confirmed.totalCustomerPay, 10000);
      expect(approvals, 1);
      await expectLater(api.rejectReceipt(confirmed), failure);
      expect(
        CustomerOrder.fromJson({
          ...snapshot(),
          'order_version': version + 1,
          'receipts': [row],
        }).supersedes(confirmed),
        isFalse,
      );
      status = 'REJECTED';
      version++;
      expect((await api.getOrder(pending.id)).receiptStatus, 'CONFIRMED');
      expect(requests, hasLength(4));
    },
    skip: !CustomerEnvironment.qa,
  );

  test(
    'submit racing startup cannot overwrite or attach a different active order',
    () async {
      respond = (req) async {
        if (req.url.path == '/v1/orders') {
          return reply({
            'orders': [order(id: 'remote-order')],
          });
        }
        return reply(order(id: 'remote-order'));
      };
      final recovery = api.recoverActiveOrder();
      final submit = expectLater(create(), failure);
      expect((await recovery)?.id, 'remote-order');
      await submit;
      expect(api.activeOrder.value?.id, 'remote-order');
      expect(posts, isEmpty);
    },
    skip: !CustomerEnvironment.qa,
  );

  test('409 with another active order recovers it without treating it as this intent', () async {
    respond = (req) async {
      if (req.method == 'POST') return reply({}, 409);
      if (req.url.path != '/v1/orders') return reply(order());
      return reply({
        'orders': [if (req.url.queryParameters['active'] == 'true') order()],
      });
    };
    await expectLater(create(), failure);
    expect(api.activeOrder.value?.id, 'ord-1');
    await restart();
    await expectLater(create(), failure);
    expect(api.activeOrder.value?.id, 'ord-1');
    expect(posts, hasLength(1));
  }, skip: !CustomerEnvironment.qa);

  test('late failed cancel cannot reconcile with another session, even with the same user', () async {
    final started = Completer<void>();
    final delayed = Completer<http.Response>();
    respond = (req) async {
      if (req.method == 'PATCH') {
        started.complete();
        return delayed.future;
      }
      return reply({
        'orders': [order()],
      });
    };
    await api.recoverActiveOrder();
    final cancel = expectLater(api.cancelOrder('ord-1'), failure);
    await started.future;
    await api.logout();
    await api.login('A', 'test');
    delayed.complete(reply({}, 401));
    await cancel;
    expect(details, isEmpty);
    expect(api.hasSession, isTrue);
    expect(api.activeOrder.value, isNull);
    expect((await api.recoverActiveOrder())?.id, 'ord-1');
  });

  test(
    'concurrent taps share one durable intent, not a cart or an address',
    () async {
      final gate = Completer<void>();
      respond = (req) async {
        await gate.future;
        return reply({
          'order': order(key: posts.single),
          'qris': {'reference_id': 'ref'},
        });
      };
      final one = create();
      final two = create();
      await expectLater(create('other'), failure);
      gate.complete();
      final results = await Future.wait([one, two]);
      expect(results.map((o) => o.id), ['ord-1', 'ord-1']);
      expect(results.first.qris?.referenceId, 'ref');
      expect(posts.single, matches(RegExp('^[a-f0-9]{32}\$')));
      expect(
        journalAtPost.single,
        contains('${CustomerEnvironment.name}:${CustomerEnvironment.api}:A'),
      );
      expect(journalAtPost.single, contains(posts.single));
      expect(journalAtPost.single, isNot(contains('private')));
      expect(
        CustomerOrder.fromJson(results.first.toJson()).idempotencyKey,
        posts.single,
      );
      await expectLater(create('other'), failure);
      expect((await create()).id, 'ord-1');
      expect(posts, hasLength(1));
    },
    skip: !CustomerEnvironment.qa,
  );

  test(
    'commit with lost response resolves by exact key, never a second POST',
    () async {
      respond = (req) async {
        if (req.method == 'POST') throw http.ClientException('lost');
        return reply({
          'orders': [order(key: posts.single)],
        });
      };
      expect((await create()).id, 'ord-1');
      expect(queries.single, {
        'customer_id': 'A',
        'idempotency_key': posts.single,
      });
      expect(api.activeOrder.value?.id, 'ord-1');
    },
    skip: !CustomerEnvironment.qa,
  );

  test(
    'startup cannot consume the terminal result of an ambiguous intent',
    () async {
      respond = (_) async => reply({}, 503);
      await expectLater(create(), failure);
      await restart();
      await expectLater(create(), failure);
      expect(posts, hasLength(1));
      respond = (req) async {
        if (req.method == 'POST') {
          return reply(order(id: 'ord-2', key: posts.last));
        }
        return reply({
          'orders': [
            if (req.url.queryParameters.containsKey('idempotency_key'))
              order(key: posts.first, version: 4, status: 'COMPLETED'),
          ],
        });
      };
      expect(await api.recoverActiveOrder(), isNull);
      expect((await create()).status, 'COMPLETED');
      expect(posts, hasLength(1));
      expect((await create()).id, 'ord-2');
      expect(posts.last, isNot(posts.first));
    },
    skip: !CustomerEnvironment.qa,
  );

  test('uncommitted retry reuses its random key only after successful reconciliation', () async {
    respond = (req) async {
      if (req.method == 'GET') return reply({'orders': []});
      return posts.length == 1 ? reply({}, 502) : reply(order(key: posts.last));
    };
    await expectLater(create(), failure);
    await restart();
    queries.clear();
    expect((await create()).id, 'ord-1');
    expect(queries, [
      {'customer_id': 'A', 'idempotency_key': posts.first},
      {'customer_id': 'A', 'active': 'true'},
    ]);
    expect(posts, [posts.first, posts.first]);
  }, skip: !CustomerEnvironment.qa);

  test(
    'malformed, foreign or wrong-key lookups do not permit a retry',
    () async {
      respond = (_) async => reply({}, 503);
      await expectLater(create(), failure);
      for (final invalid in [
        {},
        {
          'orders': [order()],
        },
        {
          'orders': [order(owner: 'B', key: posts.single)],
        },
        {
          'orders': [order(id: '', key: posts.single)],
        },
      ]) {
        respond = (_) async => reply(invalid);
        await expectLater(create(), failure);
      }
      expect(posts, hasLength(1));
      expect(api.activeOrder.value, isNull);
    },
    skip: !CustomerEnvironment.qa,
  );

  test(
    'A → guest → B ignores late create and restores A only by A’s key',
    () async {
      final started = Completer<void>();
      final delayed = Completer<http.Response>();
      respond = (_) async {
        started.complete();
        return delayed.future;
      };
      final stale = expectLater(create(), failure);
      await started.future;
      await api.logout();
      expect(await api.recoverActiveOrder(), isNull);
      await api.login('B', 'test');
      respond = (req) async => reply({
        'orders': [order(owner: 'B', id: 'ord-2')],
      });
      expect((await api.recoverActiveOrder())?.id, 'ord-2');
      delayed.complete(reply(order(key: posts.single)));
      await stale;
      expect(queries.single, {'customer_id': 'B', 'active': 'true'});
      expect(api.activeOrder.value?.id, 'ord-2');
      await api.login('A', 'test');
      respond = (_) async => reply({
        'orders': [order(key: posts.single)],
      });
      expect((await api.recoverActiveOrder())?.id, 'ord-1');
      expect(queries.last, {
        'customer_id': 'A',
        'idempotency_key': posts.single,
      });
      expect(posts, hasLength(1));
    },
    skip: !CustomerEnvironment.qa,
  );

  test(
    'version floor survives restart and list/detail cannot revive cancellation',
    () async {
      respond = (_) async => reply({
        'orders': [order(version: 5)],
      });
      expect((await api.recoverActiveOrder())?.orderVersion, 5);
      await restart();
      respond = (_) async => reply({
        'orders': [order(version: 4)],
      });
      await expectLater(api.recoverActiveOrder(), failure);
      final started = Completer<void>();
      final lateDetail = Completer<http.Response>();
      respond = (req) async {
        if (req.method == 'PATCH') {
          return reply({
            'id': 'ord-1',
            'order_version': 6,
            'status': 'CANCELLED',
          });
        }
        if (req.url.path == '/v1/orders') {
          return reply({
            'orders': [order(version: 5)],
          });
        }
        started.complete();
        return lateDetail.future;
      };
      await api.recoverActiveOrder();
      final stale = api.getOrder('ord-1');
      await started.future;
      await api.cancelOrder('ord-1');
      lateDetail.complete(reply(order(version: 5)));
      expect((await stale).status, 'CANCELLED');
      expect((await api.getMyOrders()).single.status, 'CANCELLED');
      expect(await api.recoverActiveOrder(), isNull);
      expect(api.activeOrder.value, isNull);
      expect(patches.single, '/v1/orders/ord-1/status');
      expect(posts, isEmpty);
    },
  );

  test(
    'ambiguous or rejected cancellation requires confirmed matching detail',
    () async {
      var current = order();
      var code = 200;
      respond = (req) async {
        if (req.method == 'PATCH') return reply({'ok': true}, code);
        if (req.url.path == '/v1/orders') {
          return reply({
            'orders': [current],
          });
        }
        return reply(current);
      };
      await api.recoverActiveOrder();
      await expectLater(api.cancelOrder('ord-1'), failure);
      code = 409;
      current = order(version: 2, status: 'DRIVER_ASSIGNED');
      await expectLater(api.cancelOrder('ord-1'), failure);
      expect(api.activeOrder.value?.status, 'DRIVER_ASSIGNED');
      code = 503;
      current = order(id: 'ord-2', status: 'CANCELLED', version: 3);
      await expectLater(api.cancelOrder('ord-1'), failure);
      expect(api.activeOrder.value?.id, 'ord-1');
      current = order(status: 'CANCELLED', version: 3);
      await api.cancelOrder('ord-1');
      expect(api.activeOrder.value, isNull);
      expect(posts, isEmpty);
    },
  );

  testWidgets(
    'restart → Beranda → back → Aktivitas → refresh and cancel the same ID',
    (tester) async {
      tester.view.physicalSize = const Size(390, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var current = order();
      respond = (req) async {
        if (req.url.path == '/v1/orders') {
          return reply({
            'orders': [
              if (req.url.queryParameters['active'] == 'true' &&
                  current['status'] != 'CANCELLED')
                current,
            ],
          });
        }
        if (req.method == 'PATCH') {
          if (patches.length == 1) return reply({}, 409);
          current = order(version: 3, status: 'CANCELLED');
        }
        return reply({'order': current});
      };
      await restart();
      await tester.pumpWidget(const MaterialApp(home: MainScreen()));
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      expect(
        find.text(
          CustomerEnvironment.qa
              ? 'Pesanan baru belum tersedia'
              : 'Pesanan baru belum dapat dibuat',
        ),
        findsOneWidget,
      );
      await tap('Lanjutkan pesanan aktif');
      expect(find.byType(RangkumanAktivitasScreen), findsOneWidget);
      expect(find.text('Transaksi RDN-ord-1'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(patches, isEmpty);
      await tester.tap(find.byKey(const Key('btn_nav_aktivitas')));
      await tester.pumpAndSettle();
      await tap('Lanjutkan pesanan • SEARCHING_DRIVER');
      current = order(version: 2, status: 'DRIVER_ASSIGNED');
      await tap('Perbarui status');
      expect(find.text('Driver ditemukan & menuju lokasi'), findsOneWidget);
      await tap('Batalkan pesanan');
      await tap('Ya, batalkan');
      expect(
        find.textContaining('Pembatalan belum dikonfirmasi'),
        findsOneWidget,
      );
      await tap('Batalkan pesanan');
      await tap('Ya, batalkan');
      expect(find.text('Pesanan dibatalkan'), findsOneWidget);
      expect(find.text('Batalkan pesanan'), findsNothing);
      expect(details.toSet(), {'/v1/orders/ord-1'});
      expect(patches, List.filled(2, '/v1/orders/ord-1/status'));
      expect(posts, isEmpty);
    },
  );
}
