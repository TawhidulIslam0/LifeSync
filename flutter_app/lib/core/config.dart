import 'package:flutter/foundation.dart';

class AppConfig {
  // Android emulator -> host machine. Change this for a physical device or deployment.
  static const String androidEmulatorApi = 'http://10.0.2.2:4000/api';
  static const String physicalDeviceApi = 'http://192.168.1.10:4000/api';
  static const String webApi = 'http://localhost:4000/api';
  static String get apiBaseUrl {
    if (kIsWeb) return webApi;
    return defaultTargetPlatform == TargetPlatform.android
        ? androidEmulatorApi
        : 'http://localhost:4000/api';
  }
}
