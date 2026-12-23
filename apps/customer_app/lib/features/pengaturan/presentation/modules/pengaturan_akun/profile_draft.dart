import 'dart:io';

import '../shared/settings_session.dart';

class ProfilePhotoFailure implements Exception {
  final bool nameSaved;
  const ProfilePhotoFailure({required this.nameSaved});

  @override
  String toString() => nameSaved
      ? 'Nama tersimpan, tetapi foto gagal diunggah. Coba lagi.'
      : 'Foto gagal diunggah. Coba lagi.';
}

class ProfileDraft {
  ProfileDraft(this.savedName, this.photoUrl);

  final session = SettingsSession();
  String savedName;
  String? photoUrl;
  bool _nameSaved = false;

  Future<void> save({
    required String name,
    required File? croppedPhoto,
    required bool Function() isActive,
    void Function(String)? onNameSaved,
  }) async {
    final api = session.requireActive();
    if (name != savedName) {
      final user = await api.updateProfile(name: name);
      if (!isActive()) return;
      session.requireActive();
      savedName = user.name;
      photoUrl = user.avatarUrl;
      _nameSaved = true;
      onNameSaved?.call(savedName);
    }
    if (croppedPhoto == null || !isActive()) return;
    session.requireActive();
    try {
      final url = await api.uploadFile(croppedPhoto.path, category: 'profil');
      if (url.trim().isEmpty) throw StateError('URL foto kosong');
      session.requireActive();
      photoUrl = url;
    } catch (_) {
      session.requireActive();
      throw ProfilePhotoFailure(nameSaved: _nameSaved);
    }
  }
}
