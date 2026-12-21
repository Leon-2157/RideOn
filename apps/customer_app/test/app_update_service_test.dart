import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rideon/core/services/app_update_service.dart';
import 'package:rideon/core/services/customer_api_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppUpdateService().resetForTest();
    PackageInfo.setMockInitialValues(
      appName: 'RideOn',
      packageName: 'com.rideon.customer',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  tearDown(() {
    CustomerApiService().resetForTest();
    AppUpdateService().resetForTest();
  });

  testWidgets('Shows soft update dialog with Update Sekarang and Nanti',
      (tester) async {
    CustomerApiService().resetForTest(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'app': 'customer',
            'min_version': '1.0.0',
            'min_build': 1,
            'latest_version': '1.1.0',
            'latest_build': 2,
            'update_url':
                'https://play.google.com/store/apps/details?id=com.rideon.customer',
            'message': 'Versi baru tersedia dengan perbaikan performa.',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              AppUpdateService().checkAndPromptUpdate(context);
            });
            return const Scaffold(body: Text('Home'));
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
    CustomerApiService().resetForTest(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'app': 'customer',
            'min_version': '2.0.0',
            'min_build': 5,
            'latest_version': '2.0.0',
            'latest_build': 5,
            'update_url':
                'https://play.google.com/store/apps/details?id=com.rideon.customer',
            'message': 'Silakan perbarui aplikasi untuk melanjutkan.',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              AppUpdateService().checkAndPromptUpdate(context);
            });
            return const Scaffold(body: Text('Home'));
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
    CustomerApiService().resetForTest(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'app': 'customer',
            'min_version': '1.0.0',
            'min_build': 1,
            'latest_version': '1.0.0',
            'latest_build': 1,
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              AppUpdateService().checkAndPromptUpdate(context);
            });
            return const Scaffold(body: Text('Home'));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update Sekarang'), findsNothing);
  });
}
