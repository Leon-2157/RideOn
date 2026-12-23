import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/pengaturan/presentation/modules/pengaturan_akun/profile_draft.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _profile() =>
    http.Response('{"user":{"id":"customer-a","name":"Ayu Baru"}}', 200);

void main() {
  final api = CustomerApiService();
  Future<void> mockSession(MockClient client) async {
    SharedPreferences.setMockInitialValues({CustomerApiService.sessionKey: jsonEncode({'token':'test-a','user':{'id':'customer-a'}})});
    api.resetForTest(client: client);
    await api.restoreSession();
  }

  tearDown(() => api.resetForTest());

  test('Unggah gagal: nama sudah tersimpan dan tidak dikirim ulang', () async {
    final requests = <String>[];
    await mockSession(
      MockClient((request) async {
        requests.add(request.method);
        if (request.method == 'PATCH') return _profile();
        if (requests.length == 2) {
          return http.Response('{"error":"offline"}', 503);
        }
        return http.Response(
          jsonEncode({'url': '/v1/media/private/${'a' * 64}'}),
          201,
        );
      }),
    );
    final draft = ProfileDraft('Ayu', null);
    final saved = <String>[];
    Future<void> save() => draft.save(
      name: 'Ayu Baru',
      croppedPhoto: File(AppAssets.wisataRinjani),
      isActive: () => true,
      onNameSaved: saved.add,
    );
    await expectLater(
      save(),
      throwsA(
        isA<ProfilePhotoFailure>().having(
          (e) => e.toString(),
          'message',
          contains('Nama tersimpan'),
        ),
      ),
    );
    expect(saved, ['Ayu Baru']);
    expect(draft.photoUrl, isEmpty);
    await save();
    expect(requests, ['PATCH', 'POST', 'POST']);
    expect(draft.photoUrl, startsWith('/v1/media/private/'));
  });

  test('Batal memilih foto tidak mengunggah berkas; sesi lama tidak bisa menyimpan', () async {
    final requests = <String>[];
    await mockSession(
      MockClient((request) async {
        requests.add(request.method);
        return _profile();
      }),
    );
    final draft = ProfileDraft('Ayu', null);
    await draft.save(
      name: 'Ayu Baru',
      croppedPhoto: null,
      isActive: () => true,
    );
    await api.logout();
    await expectLater(
      draft.save(name: 'Nama lain', croppedPhoto: null, isActive: () => true),
      throwsA(anything),
    );
    expect(requests, ['PATCH']);
  });
}
