import 'dart:convert';
import 'dart:io' show Platform;

import 'package:shared_preferences/shared_preferences.dart';

import '../models/admin_notification.dart';
import 'fcm_service.dart';
import 'notification_service.dart';

class AdminNotificationDelivery {
  AdminNotificationDelivery({
    AdminNotificationScheduler? local,
    AdminNotificationBanner? banner,
    bool? osShowsInForeground,
    DateTime Function()? clock,
  })  : _local = local ?? const _DeviceNotificationScheduler(),
        _banner = banner ?? _showFcmBanner,
        _osShowsInForeground = osShowsInForeground ?? Platform.isAndroid,
        _clock = clock ?? DateTime.now;

  final AdminNotificationScheduler _local;
  final AdminNotificationBanner _banner;
  final DateTime Function() _clock;

  final bool _osShowsInForeground;

  static const Duration recentWindow = Duration(hours: 24);

  static const int maxScheduled = 48;

  static const Duration _keepRecordsFor = Duration(days: 30);

  static const String _scheduledKeyPrefix = 'adminNotifications.scheduled.';
  static const String _announcedKeyPrefix = 'adminNotifications.announced.';

  static const String _manyTitleSuffix = ' yeni sistem bildirimi';

  String? _uid;

  Map<String, int> _scheduled = {};

  Map<String, int> _announced = {};

  Future<void>? _loading;

  Future<void> _syncQueue = Future<void>.value();

  Future<void> attach(String uid) {
    if (_uid == uid && _loading != null) return _loading!;
    _uid = uid;
    _scheduled = {};
    _announced = {};
    return _loading = _load(uid);
  }

  void detach({bool clearDevice = false}) {
    final String? uid = _uid;
    _uid = null;
    _loading = null;
    _scheduled = {};
    _announced = {};
    if (!clearDevice || uid == null || !_local.isSupported) return;
    _syncQueue = _syncQueue
        .then((_) => _clearDevice(uid))
        .catchError((Object e) {});
  }

  Future<void> _clearDevice(String uid) async {
    for (final String docId in await _local.pendingDocIds()) {
      await _local.cancel(docId);
    }
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_scheduledKeyPrefix$uid');
    } catch (e) {
      return;
    }
  }

  Future<void> _load(String uid) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (_uid != uid) return;
      _scheduled = _decode(prefs.getString('$_scheduledKeyPrefix$uid'));
      _announced = _decode(prefs.getString('$_announcedKeyPrefix$uid'));
    } catch (e) {
    }
  }

  static Map<String, int> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final MapEntry<dynamic, dynamic> entry in decoded.entries)
          if (entry.key is String && entry.value is int)
            entry.key as String: entry.value as int,
      };
    } catch (e) {
      return {};
    }
  }

  Future<void> _save() async {
    final String? uid = _uid;
    if (uid == null) return;
    final int oldest =
        _clock().subtract(_keepRecordsFor).millisecondsSinceEpoch;
    _scheduled.removeWhere((_, fireAt) => fireAt < oldest);
    _announced.removeWhere((_, fireAt) => fireAt < oldest);
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_scheduledKeyPrefix$uid', jsonEncode(_scheduled));
      await prefs.setString('$_announcedKeyPrefix$uid', jsonEncode(_announced));
    } catch (e) {
    }
  }

  Future<void> syncUpcoming(
    List<AdminNotification> upcoming, {
    Set<String> inFlight = const {},
  }) {
    if (!_local.isSupported) return Future<void>.value();
    return _syncQueue = _syncQueue
        .then((_) => _sync(upcoming, inFlight))
        .catchError((Object e) {});
  }

  Future<void> _sync(
    List<AdminNotification> upcoming,
    Set<String> inFlight,
  ) async {
    final String? uid = _uid;
    if (uid == null) return;
    await _loading;
    if (_uid != uid) return;

    final List<AdminNotification> wanted =
        upcoming.take(maxScheduled).toList();
    final Set<String> wantedIds = {for (final n in wanted) n.id};
    final Set<String> pending = await _local.pendingDocIds();
    if (_uid != uid) return;

    bool changed = false;
    for (final String docId in pending) {
      if (wantedIds.contains(docId) || inFlight.contains(docId)) continue;
      await _local.cancel(docId);
      if (_scheduled.remove(docId) != null) changed = true;
    }
    if (_uid != uid) return;

    final int now = _clock().millisecondsSinceEpoch;
    final int before = _scheduled.length;
    _scheduled.removeWhere(
        (docId, fireAt) => fireAt > now && !pending.contains(docId));
    if (_scheduled.length != before) changed = true;

    for (final AdminNotification notification in wanted) {
      final int fireAt = notification.fireAt.millisecondsSinceEpoch;
      if (_scheduled[notification.id] == fireAt &&
          pending.contains(notification.id)) {
        continue;
      }
      final bool scheduled = await _local.schedule(
        docId: notification.id,
        title: notification.title,
        body: notification.body,
        fireAt: notification.fireAt,
      );
      if (_uid != uid) return;
      if (scheduled) {
        _scheduled[notification.id] = fireAt;
        changed = true;
      }
    }
    if (changed) await _save();
  }

  Future<void> announce({
    required List<AdminNotification> due,
    required DateTime now,
    required bool inForeground,
    required Set<String> becameDueInForeground,
    bool inBackground = false,
  }) async {
    final String? uid = _uid;
    if (uid == null) return;
    await _loading;
    if (_uid != uid) return;

    final List<AdminNotification> toShow = [];
    final List<AdminNotification> toShowOnDevice = [];
    bool changed = false;
    for (final AdminNotification notification in due) {
      if (_announced.containsKey(notification.id)) continue;
      final int fireAt = notification.fireAt.millisecondsSinceEpoch;

      final bool stale = !notification.isUnreadFor(uid) ||
          now.difference(notification.fireAt) > recentWindow;
      if (stale) {
        _announced[notification.id] = fireAt;
        changed = true;
        continue;
      }

      if (_scheduled.containsKey(notification.id)) {
        if (becameDueInForeground.contains(notification.id) &&
            !_osShowsInForeground) {
          toShow.add(notification);
        }
        _announced[notification.id] = fireAt;
        changed = true;
        continue;
      }

      if (inForeground) {
        toShow.add(notification);
      } else if (inBackground && _local.isSupported) {
        toShowOnDevice.add(notification);
      } else {
        continue;
      }
      _announced[notification.id] = fireAt;
      changed = true;
    }
    if (changed) await _save();
    if (_uid != uid) return;
    if (toShow.isNotEmpty) _showBanner(toShow);
    if (toShowOnDevice.isEmpty || await _showOnDevice(toShowOnDevice)) return;
    if (_uid != uid) return;
    for (final AdminNotification notification in toShowOnDevice) {
      _announced.remove(notification.id);
    }
    await _save();
  }

  Future<bool> _showOnDevice(List<AdminNotification> notifications) {
    if (notifications.length == 1) {
      final AdminNotification only = notifications.single;
      return _local.showNow(
          docId: only.id, title: only.title, body: only.body);
    }
    return _local.showNow(
      docId: '',
      title: '${notifications.length}$_manyTitleSuffix',
      body: notifications.map((n) => n.title).join(' · '),
      notificationKey: notifications.map((n) => n.id).join(','),
    );
  }

  void _showBanner(List<AdminNotification> notifications) {
    if (notifications.length == 1) {
      final AdminNotification only = notifications.single;
      _banner(
        title: only.title,
        body: only.body,
        data: FcmService.adminNotificationTapData(only.id),
      );
      return;
    }
    _banner(
      title: '${notifications.length}$_manyTitleSuffix',
      body: notifications.map((n) => n.title).join(' · '),
      data: FcmService.adminNotificationTapData(''),
    );
  }
}

typedef AdminNotificationBanner = void Function({
  required String title,
  required String body,
  required Map<String, dynamic> data,
});

void _showFcmBanner({
  required String title,
  required String body,
  required Map<String, dynamic> data,
}) =>
    FcmService().showInAppBanner(title: title, body: body, data: data);

abstract class AdminNotificationScheduler {
  bool get isSupported;

  Future<bool> schedule({
    required String docId,
    required String title,
    required String body,
    required DateTime fireAt,
  });

  Future<bool> showNow({
    required String docId,
    required String title,
    required String body,
    String? notificationKey,
  });

  Future<void> cancel(String docId);

  Future<Set<String>> pendingDocIds();
}

class _DeviceNotificationScheduler implements AdminNotificationScheduler {
  const _DeviceNotificationScheduler();

  @override
  bool get isSupported => NotificationService().isSupported;

  @override
  Future<bool> schedule({
    required String docId,
    required String title,
    required String body,
    required DateTime fireAt,
  }) =>
      NotificationService().scheduleAdminNotification(
        docId: docId,
        title: title,
        body: body,
        fireAt: fireAt,
      );

  @override
  Future<bool> showNow({
    required String docId,
    required String title,
    required String body,
    String? notificationKey,
  }) =>
      NotificationService().showAdminNotification(
        docId: docId,
        title: title,
        body: body,
        notificationKey: notificationKey,
      );

  @override
  Future<void> cancel(String docId) =>
      NotificationService().cancelAdminNotification(docId);

  @override
  Future<Set<String>> pendingDocIds() =>
      NotificationService().pendingAdminNotificationDocIds();
}
