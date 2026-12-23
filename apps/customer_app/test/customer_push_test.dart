import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/services/customer_push_service.dart';
import 'package:rideon/features/aktivitas/presentation/pages/aktivitas_screen.dart';
import 'package:rideon/features/main/presentation/pages/main_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _orderA = '00000000-0000-4000-8000-000000000001';
const _orderB = '00000000-0000-4000-8000-000000000002';
const _devicePath = '/v1/auth/push-device';
const _step = Duration(seconds: 1);

Map<String, dynamic> _route(String orderId) => {
  'type': 'order_update',
  'order_id': orderId,
};

http.Response _order(String id, String owner, {int version = 1}) =>
    http.Response(
      jsonEncode({
        'id': id,
        'customer_id': owner,
        'order_code': 'QA-$version',
        'order_version': version,
        'service_type': 'RIDE_MOTOR',
        'status': 'COMPLETED',
      }),
      200,
    );

class _Platform implements CustomerPushPlatform {
  final rotations = StreamController<String>.broadcast();
  final foreground = StreamController<Map<String, dynamic>>.broadcast();
  final taps = StreamController<Map<String, dynamic>>.broadcast();
  Future<String?> Function() getToken = () async => 'fixture-token';
  Future<Map<String, dynamic>?> Function() getInitial = () async => null;
  bool permitted = true;
  Completer<bool>? pendingPrompt;
  int prompts = 0;
  int tokenReads = 0;
  int initialReads = 0;
  bool allStreamsListeningAtTokenRead = false;

  @override
  Stream<String> get tokenChanges => rotations.stream;
  @override
  Stream<Map<String, dynamic>> get foregroundMessages => foreground.stream;
  @override
  Stream<Map<String, dynamic>> get openedMessages => taps.stream;
  @override
  Future<Map<String, dynamic>?> initialMessage() {
    initialReads++;
    return getInitial();
  }

  @override
  Future<bool> permission({required bool prompt}) async {
    if (prompt) {
      prompts++;
      if (pendingPrompt case final pending?) return pending.future;
    }
    return permitted;
  }

  @override
  Future<String?> token() {
    tokenReads++;
    allStreamsListeningAtTokenRead =
        rotations.hasListener && foreground.hasListener && taps.hasListener;
    return getToken();
  }

  Future<void> dispose() async {
    await rotations.close();
    await foreground.close();
    await taps.close();
  }
}

typedef _Write = ({String? bearer, String key, int revision, String? token});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  final api = CustomerApiService();
  late _Platform platform;
  late CustomerPushService push;
  late MockClient client;
  late List<_Write> writes;
  late List<_Write> revocations;
  late List<http.Request> deviceRequests;
  late List<String> reads;
  late Future<int> Function(_Write) save;
  late Future<int> Function(_Write) revoke;
  late Future<http.Response> Function(String id, String? bearer) read;

  CustomerPushService newService() =>
      CustomerPushService.forTest(platform, retryDelays: const [_step, _step]);

  Future<void> login(String owner) async {
    await api.login(owner, 'fixture-pass');
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    platform = _Platform();
    push = newService();
    writes = [];
    revocations = [];
    deviceRequests = [];
    reads = [];
    save = (_) async => 204;
    revoke = (_) async => 204;
    read = (id, _) async => _order(id, 'A');
    client = MockClient((req) async {
      final path = req.url.path;
      final bearer = req.headers['authorization'];
      const ok = '{}';
      if (path == '/v1/auth/login' || path == '/v1/auth/me') {
        final user = path == '/v1/auth/login'
            ? jsonDecode(req.body)['identifier'] as String
            : bearer!.split('-').last;
        return http.Response(
          jsonEncode({
            'token': 'fixture-$user',
            'user': {
              'id': user,
              'name': user,
              'role': 'CUSTOMER',
              'status': 'ACTIVE',
            },
          }),
          200,
        );
      }
      if (path == '$_devicePath/revoke' || path == _devicePath) {
        deviceRequests.add(req);
        if (path == _devicePath && req.method == 'POST') {
          return http.Response('', 204);
        }
        final data = jsonDecode(req.body) as Map<String, dynamic>;
        final value = (
          bearer: bearer,
          key: data['device_key'] as String,
          revision: data['revision'] as int,
          token: data['token'] as String?,
        );
        if (path.endsWith('/revoke')) {
          revocations.add(value);
          return http.Response('', await revoke(value));
        }
        writes.add(value);
        return http.Response('', await save(value));
      }
      if (path.startsWith('/v1/orders/') && path.split('/').length == 4) {
        final id = path.split('/').last;
        reads.add(id);
        return read(id, bearer);
      }
      if (path == '/v1/orders') return http.Response('{"orders":[]}', 200);
      return http.Response(ok, 200);
    });
    api.resetForTest(client: client);
  });

  tearDown(() async {
    push.stop();
    api.resetForTest();
    await platform.dispose();
  });

  testWidgets(
    'login without restart: REST save 503 then 204 for same revision',
    (tester) async {
      expect(CustomerEnvironment.firebase, isFalse);
      CustomerPushService.instance.start(); // Disabled real adapter in debug.
      push.start();
      await tester.pump();
      expect(platform.prompts, 0);
      expect(writes, isEmpty);
      save = (_) async => writes.length == 1 ? 503 : 204;
      await login('A');
      await tester.pump();
      expect(writes.single.bearer, 'Bearer fixture-A');
      expect(writes.single.key, matches(r'^[0-9a-f]{64}$'));
      expect(deviceRequests.map((request) => request.method), ['POST', 'PUT']);
      expect(deviceRequests.first.headers['authorization'], 'Bearer fixture-A');
      expect(jsonDecode(deviceRequests.first.body), {
        'device_key': writes.first.key,
      });
      expect(push.registration, CustomerPushRegistration.awaitingServer);
      await tester.pump(_step);
      expect(writes, [writes.first, writes.first]);
      expect(platform.tokenReads, 1);
      expect(push.registration, CustomerPushRegistration.registered);
    },
  );

  testWidgets('bounded retries stop and resume re-arms registration', (
    tester,
  ) async {
    save = (_) async => 503;
    await login('A');
    push.start();
    await tester.pump();
    await tester.pump(_step);
    await tester.pump(_step);
    expect(writes.length, 3);
    await tester.pump(const Duration(minutes: 1));
    expect(writes.length, 3);
    expect(push.registration, CustomerPushRegistration.awaitingServer);
    save = (_) async => 204;
    push.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(writes.length, 4);
    expect(writes.last, writes.first);
    expect(push.registration, CustomerPushRegistration.registered);
  });

  testWidgets('failed initial token leaves listeners installed', (
    tester,
  ) async {
    platform.getToken = () async =>
        throw StateError('fixture token unavailable');
    await login('A');
    push.start();
    await tester.pump();
    expect(writes, isEmpty);
    expect(push.registration, CustomerPushRegistration.awaitingToken);
    expect(platform.allStreamsListeningAtTokenRead, isTrue);
    platform.rotations.add('refreshed-token');
    await tester.pump();
    expect(writes.single.token, 'refreshed-token');
    expect(platform.tokenReads, 1);
    expect(push.registration, CustomerPushRegistration.registered);
  });

  testWidgets(
    'early token waits for permission; disabling it revokes the binding',
    (tester) async {
      final prompt = Completer<bool>();
      platform.pendingPrompt = prompt;
      platform.permitted = false;
      await login('A');
      push.start();
      await tester.pump();
      platform.rotations.add('token-before-permission');
      await tester.pump();
      expect(writes, isEmpty);

      platform.permitted = true;
      prompt.complete(true);
      await tester.pump();
      expect(writes.single.token, 'token-before-permission');
      expect(platform.tokenReads, 0);
      expect(platform.prompts, 1);
      expect(push.registration, CustomerPushRegistration.registered);

      platform.permitted = false;
      push.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(revocations.single.revision, greaterThan(writes.single.revision));
      expect(push.registration, CustomerPushRegistration.permissionDenied);
    },
  );

  testWidgets(
    'rotation fences an in-flight save, even when the token changes back',
    (tester) async {
      final delayed = Completer<int>();
      save = (write) async =>
          write.token == 'rotated-token' ? delayed.future : 204;
      await login('A');
      push.start();
      await tester.pump();
      platform.rotations.add('rotated-token');
      await tester.pump();
      expect(push.registration, CustomerPushRegistration.awaitingServer);
      platform.rotations.add('fixture-token');
      await tester.pump();
      expect(writes.map((write) => write.token), [
        'fixture-token',
        'rotated-token',
        'fixture-token',
      ]);
      expect(writes.map((write) => write.revision), [1, 2, 3]);
      expect(push.registration, CustomerPushRegistration.registered);
      delayed.complete(503);
      await tester.pump();
      await tester.pump(_step);
      expect(writes.length, 3);
    },
  );

  testWidgets('logout during retry cancels A and unlinks before B binds', (
    tester,
  ) async {
    save = (write) async => write.bearer == 'Bearer fixture-A' ? 503 : 204;
    await login('A');
    push.start();
    await tester.pump();
    await api.logout();
    await tester.pump();
    expect(push.registration, CustomerPushRegistration.inactive);
    final unlink = revocations.single;
    expect(unlink.key, writes.single.key);
    expect(unlink.bearer, isNull);
    expect(unlink.token, isNull);
    expect(deviceRequests.last.method, 'POST');
    expect(unlink.revision, greaterThan(writes.single.revision));
    await login('B');
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(writes.map((w) => w.bearer), [
      'Bearer fixture-A',
      'Bearer fixture-B',
    ]);
    expect(writes.last.key, unlink.key);
    expect(writes.last.revision, greaterThan(unlink.revision));
    expect(push.registration, CustomerPushRegistration.registered);
  });

  testWidgets('direct account switch ignores delayed completion of A', (
    tester,
  ) async {
    final delayed = Completer<int>();
    save = (write) async =>
        write.bearer == 'Bearer fixture-A' ? delayed.future : 204;
    await login('A');
    push.start();
    await tester.pump();
    expect(writes.single.bearer, 'Bearer fixture-A');
    await login('B');
    await tester.pump();
    expect(revocations.single.revision, greaterThan(writes.first.revision));
    expect(writes.last.bearer, 'Bearer fixture-B');
    expect(writes.last.revision, greaterThan(revocations.single.revision));
    delayed.complete(204);
    await tester.pump();
    await tester.pump(_step);
    expect(writes.length, 2);
    expect(push.registration, CustomerPushRegistration.registered);
  });

  testWidgets(
    'offline logout resumes durable revocation after a restart as guest',
    (tester) async {
      await login('A');
      push.start();
      await tester.pump();
      revoke = (_) async => 503;
      await api.logout();
      await tester.pump();
      final first = revocations.single;
      push.stop();
      api.resetForTest(client: client);
      await api.restoreSession();
      expect(api.hasSession, isFalse);
      revoke = (_) async => 204;
      push = newService()..start();
      await tester.pump();
      expect(revocations, [first, first]);
      expect(writes.length, 1);
      expect(platform.tokenReads, 1);
    },
  );

  testWidgets(
    'restored launch, foreground action and background tap open freshly owned orders',
    (tester) async {
      await login('A');
      api.resetForTest(client: client);
      await api.restoreSession();
      platform.getInitial = () async => _route(_orderA);
      var version = 1;
      read = (id, bearer) async => bearer == 'Bearer fixture-A'
          ? _order(id, 'A', version: version)
          : http.Response('', 403);
      push.start();
      await tester.pump();
      expect(reads, isEmpty);
      expect(platform.initialReads, 1);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: MainScreen(pushService: push),
        ),
      );
      await tester.pumpAndSettle();
      final screen = find.byType(RangkumanAktivitasScreen);
      expect(
        tester.widget<RangkumanAktivitasScreen>(screen).order?.id,
        _orderA,
      );
      navigator.currentState!.pop();
      await tester.pumpAndSettle();

      platform.foreground.add({..._route(_orderA), 'body': 'DO NOT SHOW'});
      await tester.pumpAndSettle();
      expect(find.text('DO NOT SHOW'), findsNothing);
      expect(screen, findsNothing);
      expect(find.text('Ada pembaruan pesanan.'), findsOneWidget);
      final beforeAction = reads.length;
      version = 2;
      await tester.tap(find.text('Lihat'));
      await tester.pumpAndSettle();
      expect(reads.length, greaterThan(beforeAction));
      expect(
        tester.widget<RangkumanAktivitasScreen>(screen).order?.orderVersion,
        2,
      );
      navigator.currentState!.pop();
      await tester.pumpAndSettle();

      platform.taps.add(_route(_orderB));
      await tester.pumpAndSettle();
      expect(
        tester.widget<RangkumanAktivitasScreen>(screen).order?.id,
        _orderB,
      );
      expect(reads.last, _orderB);
    },
  );

  testWidgets(
    'denied permission and invalid or unowned routes do not navigate',
    (tester) async {
      platform.permitted = false;
      platform.getInitial = () async => _route(_orderA);
      await login('A');
      final opened = <CustomerOrder>[];
      final previewed = <CustomerPushRoute>[];
      final detach = push.attach(
        onForeground: previewed.add,
        onOpen: opened.add,
      );
      addTearDown(detach);
      push.start();
      await tester.pump();
      expect(push.registration, CustomerPushRegistration.permissionDenied);
      expect(platform.tokenReads, 0);
      expect(writes, isEmpty);
      expect(reads, isEmpty);

      platform.permitted = true;
      push.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(platform.prompts, 1);
      platform.foreground.add({'type': 'other', 'order_id': _orderA});
      platform.taps.add(_route('../orders/unsafe'));
      await tester.pump();
      expect(reads, isEmpty);

      read = (id, _) async => _order(id, id == _orderA ? 'B' : '');
      platform.foreground.add(_route(_orderA));
      platform.taps.add(_route(_orderB));
      await tester.pump();
      expect(reads, unorderedEquals([_orderA, _orderB]));
      expect(previewed, isEmpty);
      expect(opened, isEmpty);
    },
  );

  testWidgets(
    'guest launch payload and order reads delayed across accounts stay closed',
    (tester) async {
      final initial = Completer<Map<String, dynamic>?>();
      platform.getInitial = () => initial.future;
      final opened = <CustomerOrder>[];
      final detach = push.attach(onForeground: (_) {}, onOpen: opened.add);
      addTearDown(detach);
      push.start();
      await login('A');
      initial.complete(_route(_orderA));
      await tester.pump();
      expect(reads, isEmpty);
      final delayed = Completer<http.Response>();
      read = (_, _) => delayed.future;
      platform.taps.add(_route(_orderA));
      await tester.pump();
      expect(reads, [_orderA]);
      await login('B');
      delayed.complete(_order(_orderA, 'A'));
      await tester.pump();
      expect(opened, isEmpty);
    },
  );
}
