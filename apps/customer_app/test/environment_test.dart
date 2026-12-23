import 'dart:convert';

import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('ENV-01: application fonts load without network', () async {
    GoogleFonts.config.allowRuntimeFetching = false;
    GoogleFonts.poppinsTextTheme();
    for (final weight in [
      FontWeight.w300,
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
      FontWeight.w800,
    ]) {
      GoogleFonts.poppins(fontWeight: weight);
      if (weight != FontWeight.w800) GoogleFonts.roboto(fontWeight: weight);
    }
    GoogleFonts.roboto(fontStyle: FontStyle.italic);
    await GoogleFonts.pendingFonts();
  });
  test(
    'ENV-01/02 offline: only loopback, no demo, Firebase or third-party media',
    () async {
      SharedPreferences.setMockInitialValues({});
      final requests = <Uri>[];
      final api = CustomerApiService()
        ..resetForTest(
          client: MockClient((req) async {
            requests.add(req.url);
            expect(req.followRedirects, isFalse);
            throw http.ClientException('offline');
          }),
        );
      expect(CustomerEnvironment.firebase, isFalse);
      expect(CustomerApiService.enableLocalFallback, isFalse);
      expect(
        api.resolveUrl('https://api.rideons.app/uploads/image.png'),
        isEmpty,
      );
      expect(api.resolveUrl('//other.invalid/test'), isEmpty);
      expect(
        api.resolveUrl('/uploads/menu.png'),
        '${CustomerEnvironment.local}/uploads/menu.png',
      );
      await expectLater(
        api.login('test', 'wrong'),
        throwsA(isA<CustomerApiException>()),
      );
      await expectLater(
        api.getPublicMenus(),
        throwsA(isA<CustomerApiException>()),
      );
      expect(requests.map((u) => u.origin), [
        CustomerEnvironment.local,
        CustomerEnvironment.local,
      ]);
      expect(await OsmNominatimService().searchPlaces('test'), isEmpty);
    },
  );
  test(
    'ENV-01: mismatched or legacy API receives only anonymous health probes',
    () async {
      SharedPreferences.setMockInitialValues({});
      final api = CustomerApiService()..resetForTest();
      addTearDown(() => api.resetForTest());
      expect(
        CustomerEnvironment.local,
        CustomerEnvironment.qa
            ? 'http://127.0.0.1:18088'
            : 'http://127.0.0.1:8088',
      );
      for (final (environment, database) in [
        (null, 'connected'),
        ('production', 'connected'),
        (CustomerEnvironment.qa ? 'development' : 'qa', 'connected'),
        (CustomerEnvironment.name, null),
        (CustomerEnvironment.name, 'unavailable'),
        (CustomerEnvironment.name, 'connected'),
      ]) {
        final valid =
            environment == CustomerEnvironment.name && database == 'connected';
        final seen = <http.Request>[];
        await http.runWithClient(
          () async {
            await expectLater(
              api.login('synthetic', 'not-a-password'),
              throwsA(isA<CustomerApiException>()),
            );
            if (!valid) {
              await expectLater(
                api.getPublicMenus(query: 'synthetic'),
                throwsA(isA<CustomerApiException>()),
              );
            }
          },
          () => MockClient((request) async {
            seen.add(request);
            if (request.url.path != '/v1/health') {
              return http.Response('{}', 401);
            }
            return http.Response(
              jsonEncode({
                'service': 'rideon-api',
                'environment': ?environment,
                'database': ?database,
                if (environment != null) 'customer_auth_contract': 1,
              }),
              200,
            );
          }),
        );
        expect(seen.map((r) => r.url.path), [
          '/v1/health',
          valid ? '/v1/auth/login' : '/v1/health',
        ]);
        for (final req in seen.where((r) => r.url.path == '/v1/health')) {
          expect(req.url.query, isEmpty);
          expect(req.headers.containsKey('Authorization'), isFalse);
          expect(req.body, isEmpty);
          expect(req.followRedirects, isFalse);
        }
      }
    },
  );
  testWidgets('Public media refuses redirects and never sends credentials', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final api = CustomerApiService()
      ..resetForTest(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            '',
            302,
            headers: {'location': 'https://outside.invalid/image'},
          );
        }),
      );
    addTearDown(() => api.resetForTest());
    await tester.pumpWidget(
      const MaterialApp(
        home: RideOnNetworkImage(imageUrl: '/uploads/redirect.png'),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests.single.followRedirects, isFalse);
    expect(requests.single.headers.containsKey('authorization'), isFalse);
    expect(requests.single.url.origin, CustomerEnvironment.local);
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
  });
}
