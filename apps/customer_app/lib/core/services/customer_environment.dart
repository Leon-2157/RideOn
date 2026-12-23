import 'package:flutter/foundation.dart';

abstract final class CustomerEnvironment {
  static const name = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'development',
  );
  // ADB reverse is device-wide. Never reuse the dev mapping in a QA build.
  static const local = name == 'qa'
      ? 'http://127.0.0.1:18088'
      : 'http://127.0.0.1:8088';
  static const configured = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: local,
  );
  static const qa = kDebugMode && name == 'qa';
  static const production = kReleaseMode && name == 'production';
  static const api = production && configured == 'https://api.rideons.app'
      ? configured
      : (kDebugMode && (name == 'development' || qa) && configured == local
            ? local
            : '');
  static const media = String.fromEnvironment(
    'MEDIA_BASE_URL',
    defaultValue: api,
  );
  // No provider has been approved for development or QA.
  static const firebase =
      production && api != '' && bool.fromEnvironment('ENABLE_FIREBASE');
  static const places = '';
  static const tiles = '';
  static const routing = '';
}
