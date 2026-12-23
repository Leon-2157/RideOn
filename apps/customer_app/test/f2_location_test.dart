import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/widgets/order_pin_sheet.dart';
import 'package:rideon/features/pengaturan/presentation/pages/lokasi_anda_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Position _fix({DateTime? time, double accuracy = 10}) => Position(
  latitude: 5,
  longitude: 97,
  timestamp: time ?? DateTime.now(),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

class _Gps extends GeolocatorPlatform {
  bool enabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  int prompts = 0;
  int lastReads = 0;
  int currentReads = 0;
  Future<Position?> Function() last = () async => null;
  Future<Position> Function() current = () async => _fix();

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    prompts++;
    return permission;
  }

  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) {
    lastReads++;
    return last();
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    currentReads++;
    return current();
  }
}

class _Client extends Fake implements HttpClient {
  final int status;
  final requests = <_Request>[];
  _Client(this.status);

  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    final request = _Request(url, status);
    requests.add(request);
    return request;
  }

  @override
  void close({bool force = false}) {}
}

class _Request extends Fake implements HttpClientRequest {
  @override
  final Uri uri;
  final int status;
  _Request(this.uri, this.status);

  @override
  bool followRedirects = true;
  @override
  final headers = _Headers();
  @override
  Future<HttpClientResponse> close() async => _Response(status);
}

class _Headers extends Fake implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _Response extends Fake implements HttpClientResponse {
  @override
  final int statusCode;
  _Response(this.statusCode);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = CustomerApiService();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api.resetForTest();
  });
  tearDown(() => api.resetForTest());

  group('T1-09', () {
    late _Gps gps;
    setUp(() {
      final original = GeolocatorPlatform.instance;
      gps = _Gps();
      GeolocatorPlatform.instance = gps;
      addTearDown(() => GeolocatorPlatform.instance = original);
    });

    test('GPS expires at the cutoff and cannot be selected in the future', () {
      final now = DateTime.utc(2026);
      OrderLocation? select(DateTime? time) => OrderLocation.select(
        label: 'GPS',
        address: 'QA',
        lat: 5,
        lng: 97,
        source: PinSource.gps,
        updatedAt: time,
        now: now,
      );
      expect(select(null), isNull);
      for (final time in [
        now.subtract(OrderLocation.maxGpsAge),
        now.add(const Duration(microseconds: 1)),
      ]) {
        expect(OrderLocation.usableFix(_fix(time: time), now: now), isFalse);
        expect(select(time), isNull);
      }
      final pin = select(now)!;
      expect(pin.matches('QA', now: now.add(OrderLocation.maxGpsAge)), isFalse);
      expect(
        OrderLocation.usableFix(_fix(time: now, accuracy: 50), now: now),
        isTrue,
      );
    });

    test(
      'stale, future and inaccurate fixes require a valid fresh reading',
      () async {
        final now = DateTime.now();
        for (final invalid in [
          _fix(time: now.subtract(const Duration(minutes: 3))),
          _fix(time: now.add(const Duration(minutes: 1))),
          _fix(accuracy: 51),
          _fix(accuracy: 0),
          _fix(accuracy: double.nan),
        ]) {
          gps.last = () async => invalid;
          gps.current = () async => invalid;
          expect(await OsmNominatimService.positionFix(), isNull);
          final fresh = _fix();
          gps.current = () async => fresh;
          expect(await OsmNominatimService.positionFix(), same(fresh));
        }
        final last = _fix();
        gps.last = () async => last;
        expect(await OsmNominatimService.positionFix(), same(last));
        expect(gps.currentReads, 10);
      },
    );

    test(
      'disabled and denied GPS do not read; a passive check never prompts',
      () async {
        gps.enabled = false;
        expect(await OsmNominatimService.requestAndGetUserPosition(), isNull);
        gps.enabled = true;
        gps.permission = LocationPermission.deniedForever;
        expect(await OsmNominatimService.requestAndGetUserPosition(), isNull);
        gps.permission = LocationPermission.denied;
        expect(await OsmNominatimService.tryGetKnownUserPosition(), isNull);
        expect(gps.prompts, 0);
        await OsmNominatimService.requestAndGetUserPosition();
        await OsmNominatimService.requestAndGetUserPosition();
        expect(gps.prompts, 1);
        expect(gps.lastReads + gps.currentReads, 0);
      },
    );

    test(
      'revocation blocks last-known, fallback and in-flight current fixes',
      () async {
        for (final last in [_fix(), null]) {
          gps.permission = LocationPermission.always;
          gps.last = () async {
            gps.permission = LocationPermission.denied;
            return last;
          };
          expect(
            await OsmNominatimService.positionFix(requestPermission: true),
            isNull,
          );
        }
        expect(gps.currentReads, 0);
        gps.permission = LocationPermission.whileInUse;
        gps.last = () async => null;
        gps.current = () async {
          gps.permission = LocationPermission.deniedForever;
          return _fix();
        };
        expect(await OsmNominatimService.tryGetKnownUserPosition(), isNull);
        expect(gps.currentReads, 1);
        expect(gps.prompts, 0);
      },
    );

    test(
      'a late GPS fix belongs to neither a new session nor a disabled service',
      () async {
        gps.last = () async {
          await api.logout();
          return _fix();
        };
        expect(await OsmNominatimService.positionFix(), isNull);
        gps.last = () async {
          gps.enabled = false;
          return _fix();
        };
        expect(await OsmNominatimService.positionFix(), isNull);
        expect(gps.currentReads, 0);
      },
    );

    testWidgets(
      'revocation before confirmation clears GPS but keeps manual entry',
      (tester) async {
        OrderLocation? selected;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async => selected = await showOrderPinSheet(
                    context,
                    title: 'Pin',
                    address: 'QA',
                    locate: true,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.text('5.0'), findsOneWidget);
        gps.permission = LocationPermission.denied;
        await tester.tap(find.text('Konfirmasi pin'));
        await tester.pumpAndSettle();
        expect(selected, isNull);
        expect(find.text('5.0'), findsNothing);
        await tester.enterText(find.widgetWithText(TextField, 'Lintang'), '6');
        await tester.enterText(find.widgetWithText(TextField, 'Bujur'), '98');
        await tester.tap(find.text('Konfirmasi pin'));
        await tester.pumpAndSettle();
        expect(selected?.source, PinSource.manual);
        expect(selected?.address, 'QA');
        expect(gps.prompts, 0);
      },
    );

    testWidgets(
      'GPS without a provider never locks or saves a made-up address',
      (tester) async {
        await tester.pumpWidget(const MaterialApp(home: LokasiAndaScreen()));
        await tester.tap(find.byKey(const Key('btn_gunakan_titik_gps')));
        await tester.pumpAndSettle();
        expect(gps.lastReads, 0);
        expect(gps.currentReads, 1);
        expect(find.text('Alamat tidak tersedia. Coba lagi.'), findsOneWidget);
        expect(find.textContaining('Titik Peta ('), findsNothing);
        expect(find.text('Lokasi berhasil dikunci!'), findsNothing);
        final save = find.byKey(const Key('btn_simpan_titik_lokasi'));
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(find.byType(LokasiAndaScreen), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
      },
    );
  });

  group('T1-10', () {
    const places = '[{"display_name":"QA","lat":5.1,"lon":97.1}]';
    test(
      'only provider data is cached, not the origin or a mutable result',
      () async {
        final requests = <Uri>[];
        final service = OsmNominatimService(
          httpGetOverride: (uri) async {
            requests.add(uri);
            return places;
          },
        );
        final a = await service.searchPlaces('qa', nearLat: 5, nearLng: 97);
        final b = await service.searchPlaces(' QA ', nearLat: 7, nearLng: 99);
        expect(b.single.distanceKm, greaterThan(a.single.distanceKm!));
        final unknown = await service.searchPlaces('qa');
        expect(unknown.single.distanceKm, isNull);
        expect(unknown.clear, throwsUnsupportedError);
        expect(
          requests.single.queryParameters.keys,
          unorderedEquals([
            'q',
            'format',
            'addressdetails',
            'limit',
            'countrycodes',
            'accept-language',
          ]),
        );
        await service.searchPlaces('qa', limit: 1);
        expect(requests, hasLength(2));
      },
    );

    test(
      'restore, logout and login isolate cache and late search/reverse replies',
      () async {
        SharedPreferences.setMockInitialValues({
          CustomerApiService.sessionKey: jsonEncode({
            'token': 'a',
            'user': {'id': 'A'},
          }),
        });
        api.resetForTest(
          client: MockClient(
            (_) async => http.Response('{"token":"b","user":{"id":"B"}}', 200),
          ),
        );
        final search = Completer<String>();
        final reverse = Completer<String>();
        int count = 0;
        final service = OsmNominatimService(
          httpGetOverride: (uri) async {
            if (uri.path == '/reverse') return reverse.future;
            count++;
            if (count == 3) return search.future;
            return places;
          },
        );
        await service.searchPlaces('qa');
        await api.restoreSession();
        expect(api.cachedUserId, 'A');
        await service.searchPlaces('qa');
        expect(count, 2);
        final oldSearch = service.searchPlaces('delayed');
        final oldReverse = service.reverseGeocode(5, 97);
        await api.logout();
        await service.searchPlaces('qa');
        await api.login('B', 'test');
        await service.searchPlaces('qa');
        search.complete(places);
        reverse.complete('{"display_name":"old"}');
        expect(await oldSearch, isEmpty);
        expect(await oldReverse, isNull);
        expect(await service.searchPlaces('delayed'), hasLength(1));
        expect(count, 6);
      },
    );

    test('disabled, invalid, failed and malformed reverse lookups yield no address', () async {
      expect(await OsmNominatimService().reverseGeocode(5, 97), isNull);
      var calls = 0;
      final service = OsmNominatimService(
        httpGetOverride: (uri) async {
          calls++;
          throw HttpException('offline', uri: uri);
        },
      );
      expect(await service.reverseGeocode(double.nan, 97), isNull);
      expect(await service.reverseGeocode(5, 181), isNull);
      expect(await service.reverseGeocode(0, 0), isNull);
      expect(calls, 0);
      expect(await service.reverseGeocode(5, 97), isNull);
      await expectLater(
        service.searchPlaces('private'),
        throwsA(
          isA<CustomerApiException>().having(
            (e) => e.message,
            'safe message',
            'Pencarian tempat tidak tersedia.',
          ),
        ),
      );
      for (final raw in [
        '{}',
        '[]',
        'not json',
        '{"display_name":" "}',
        '{"error":"failed","display_name":"invalid"}',
      ]) {
        final broken = OsmNominatimService(httpGetOverride: (_) async => raw);
        expect(await broken.reverseGeocode(5, 97), isNull);
      }
    });

    test(
      'redirects and provider errors do not retry, follow or disclose the URI',
      () async {
        for (final status in [301, 302, 303, 307, 308, 503]) {
          final client = _Client(status);
          final service = OsmNominatimService.withClient(() => client);
          await expectLater(
            service.searchPlaces('private'),
            throwsA(isA<CustomerApiException>()),
          );
          expect(await service.reverseGeocode(5, 97), isNull);
          expect(client.requests.map((r) => r.uri.path), [
            '/search',
            '/reverse',
          ]);
          for (final request in client.requests) {
            expect(request.followRedirects, isFalse);
            expect(request.uri.host, 'places.test.invalid');
          }
        }
      },
    );
  });
}
