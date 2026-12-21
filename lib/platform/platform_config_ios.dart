import 'package:flutter/widgets.dart';

import '../services/fcm_service.dart';
import 'platform_config.dart';

/// iOS-specific platform configuration.
/// 
/// Handles:
/// - FCM push notifications with APNs
/// - Foreground notification presentation options
/// - Notification permission requests
/// 
/// Native setup required:
/// - Enable Push Notifications capability in Xcode
/// - Enable Background Modes > Remote notifications
/// - Upload APNs key to Firebase Console
class IosPlatformConfig implements PlatformConfig {
  GlobalKey<NavigatorState>? _navigatorKey;

  @override
  String get platformName => 'iOS';

  @override
  bool get supportsPushNotifications => true;

  @override
  bool get supportsLocalNotifications => true;

  @override
  Future<void> initialize({
    required GlobalKey<NavigatorState> navigatorKey,
  }) async {
    _navigatorKey = navigatorKey;

    // Configure notifications
    await configurePushNotifications();
    await configureLocalNotifications();
  }

  @override
  Future<void> configurePushNotifications() async {
    // Initialize FCM service (handles token save, message handlers, etc.)
    await FcmService().initFcmService(navigatorKey: _navigatorKey!);
  }

  @override
  Future<void> configureLocalNotifications() async {
    // Local notifications are handled by NotificationService
  }

  @override
  Future<void> dispose() async {
  }
}

