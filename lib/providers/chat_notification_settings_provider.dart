import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/fcm_service.dart';

class ChatNotificationSettingsProvider extends ChangeNotifier {
  ChatNotificationSettingsProvider({
    FirebaseFirestore? db,
    String? Function()? currentUid,
    Future<String?> Function()? deviceToken,
    bool? fcmSupported,
    this.writeTimeout = const Duration(seconds: 5),
  })  : _dbOverride = db,
        _currentUidOverride = currentUid,
        _deviceTokenOverride = deviceToken,
        _fcmSupportedOverride = fcmSupported;

  static const String _usersCollection = 'users';

  final FirebaseFirestore? _dbOverride;
  final String? Function()? _currentUidOverride;
  final Future<String?> Function()? _deviceTokenOverride;
  final bool? _fcmSupportedOverride;
  final Duration writeTimeout;

  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;

  String? get _currentUid => _currentUidOverride != null
      ? _currentUidOverride()
      : FirebaseAuth.instance.currentUser?.uid;

  Future<String?> _deviceToken() => _deviceTokenOverride != null
      ? _deviceTokenOverride()
      : FcmService().deviceToken();

  bool get _fcmSupported => _fcmSupportedOverride ?? FcmService.isSupported;

  bool canMuteOnThisDevice(String uid) =>
      _fcmSupported && FcmService.isAdmin(uid);

  Future<bool> isMutedOnThisDevice() async {
    final String? uid = _currentUid;
    if (uid == null) return false;
    return FcmService.isChatMutedIn(await SharedPreferences.getInstance(), uid);
  }

  Future<bool> setMutedOnThisDevice(bool muted) async {
    final String? uid = _currentUid;
    if (uid == null || !canMuteOnThisDevice(uid)) {
      throw StateError('Bu cihazda sohbet bildirimi ayarı yapılamaz.');
    }
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(FcmService.chatMutedKey(uid), muted);
    try {
      final String? token = await _deviceToken().timeout(writeTimeout);
      if (token == null) return false;
      await _db.collection(_usersCollection).doc(uid).update({
        FcmService.chatMutedTokensField: muted
            ? FieldValue.arrayUnion([token])
            : FieldValue.arrayRemove([token]),
      }).timeout(writeTimeout);
      return true;
    } catch (e) {
      return false;
    }
  }
}
