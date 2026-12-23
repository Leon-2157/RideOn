import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:page_toko/services/app_update_service.dart';
import 'package:page_toko/services/toko_api_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppUpdateService().resetForTest();
    TokoApiService.enableLocalFallback = false;
    TokoApiService().clientOverride = null;
    PackageInfo.setMockInitialValues(
      appName: 'RideOn Toko',
      packageName: 'com.rideon.page_toko',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  tearDown(() {
    TokoApiService().clientOverride = null;
    TokoApiService.enableLocalFallback = false;
    AppUpdateService().resetForTest();
  });

  testWidgets('Shows soft update dialog with Update Sekarang and Nanti',
      (tester) async {
    TokoApiService().clientOverride = MockClient((request) async {
      expect(request.url.path, '/v1/app-version');
      expect(request.url.queryParameters['app'], 'toko');
      return http.Response(
        jsonEncode({
          'app': 'toko',
          'min_version': '1.0.0',
          'min_build': 1,
          'latest_version': '1.1.0',
          'latest_build': 2,
          'update_url': 'https://rideon.my.id/downloads/rideon-toko.apk',
          'message': 'Versi baru RideOn Toko tersedia.',
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              AppUpdateService().checkAndPromptUpdate(context);
            });
            return const Scaffold(body: Text('Toko Home'));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update Tersedia'), findsOneWidget);
    expect(find.text('Versi 1.1.0 (2)'), findsOneWidget);
    expect(find.text('Update Sekarang'), findsOneWidget);
    expect(find.text('Nanti'), findsOneWidget);

    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(find.text('Update Tersedia'), findsNothing);
  });

  testWidgets('Shows force update dialog without Nanti when build < min_build',
      (tester) async {
    TokoApiService().clientOverride = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'app': 'toko',
          'min_version': '2.0.0',
          'min_build': 5,
          'latest_version': '2.0.0',
          'latest_build': 5,
          'update_url': 'https://rideon.my.id/downloads/rideon-toko.apk',
          'message': 'Silakan perbarui aplikasi RideOn Toko untuk melanjutkan.',
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              AppUpdateService().checkAndPromptUpdate(context);
            });
            return const Scaffold(body: Text('Toko Home'));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pembaruan Wajib'), findsOneWidget);
    expect(find.text('Update Sekarang'), findsOneWidget);
    expect(find.text('Nanti'), findsNothing);
  });

  testWidgets('Does not show dialog when already on latest build',
      (tester) async {
    TokoApiService().clientOverride = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'app': 'toko',
          'min_version': '1.0.0',
          'min_build': 1,
          'latest_version': '1.0.0',
          'latest_build': 1,
          'update_url': 'https://rideon.my.id/downloads/rideon-toko.apk',
          'message': 'Sudah terbaru.',
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              AppUpdateService().checkAndPromptUpdate(context);
            });
            return const Scaffold(body: Text('Toko Home'));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update Tersedia'), findsNothing);
    expect(find.text('Pembaruan Wajib'), findsNothing);
  });
}
