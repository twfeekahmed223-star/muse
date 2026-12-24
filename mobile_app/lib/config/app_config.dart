/// Central production config for Railway US + Google Sign-In.
class AppConfig {
  static const String defaultRailwayUrl = String.fromEnvironment(
    'SERVER_URL',
    defaultValue: 'https://muse-production-ff11025a.up.railway.app',
  );

  static const String defaultGoogleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '951609677705-42titah7gi825cd17kfr9etsatb39u62.apps.googleusercontent.com',
  );

  static String get fallbackServerUrl => defaultRailwayUrl;
}
