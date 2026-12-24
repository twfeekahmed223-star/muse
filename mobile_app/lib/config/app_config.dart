import 'package:flutter/foundation.dart' show kIsWeb;

/// Central production config for Railway US + Google Sign-In.
/// You can override both values at build time with --dart-define OR inside the app UI!
class AppConfig {
  /// Replace with your Railway US domain after deploying, e.g.:
  /// https://muse-community-production.up.railway.app
  static const String defaultRailwayUrl = String.fromEnvironment(
    'SERVER_URL',
    defaultValue: '',
  );

  /// Your Google Cloud OAuth 2.0 Web Client ID (used to verify Google ID tokens on Railway).
  /// Example: 1234567890-xxxxxxxx.apps.googleusercontent.com
  static const String defaultGoogleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  static String get fallbackServerUrl {
    if (defaultRailwayUrl.isNotEmpty) return defaultRailwayUrl;
    return kIsWeb ? 'http://localhost:4000' : 'http://10.0.2.2:4000';
  }
}
