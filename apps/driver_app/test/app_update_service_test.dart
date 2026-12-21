import 'dart:convert';
import 'package:driver_app/services/app_update_service.dart';
import 'package:driver_app/services/driver_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppUpdateService().resetForTest();
    PackageInfo.setMockInitialValues(
      appName: 'RideOn Driver',
      packageName: 'com.rideon.driver',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  tearDown(() {
    DriverApiService().resetForTest();
    AppUpdateService().resetForTest();
  });

  testWidgets('Shows soft update dialog with Update Sekarang and Nanti',
      (tester) async {
    DriverApiService().resetForTest(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'app': 'driver',
            'min_version': '1.0.0',
            'min_build': 1,
            'latest_version': '1.1.0',
            'latest_build': 2,
            'update_url':
                'https://play.google.com/store/apps/details?id=com.rideon.driver',
            'message': 'Versi baru RideOn Driver tersedia.',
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
            return const Scaffold(body: Text('Driver Home'));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update Tersedia'), findsOneWidget);
    expect(find.text('Versi 1.1.0 (2)'), findsOneWidget);
    expect(find.text('Update Sekarang'), findsOneWidget);
    expect(find.text('Nanti'), findsOneWidget);
  });

  testWidgets('Shows force update dialog without Nanti when build < min_build',
      (tester) async {
    DriverApiService().resetForTest(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'app': 'driver',
            'min_version': '2.0.0',
            'min_build': 3,
            'latest_version': '2.0.0',
            'latest_build': 3,
            'update_url':
                'https://play.google.com/store/apps/details?id=com.rideon.driver',
            'message': 'Update wajib untuk mitra driver.',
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
            return const Scaffold(body: Text('Driver Home'));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pembaruan Wajib'), findsOneWidget);
    expect(find.text('Update Sekarang'), findsOneWidget);
    expect(find.text('Nanti'), findsNothing);
  });
}
