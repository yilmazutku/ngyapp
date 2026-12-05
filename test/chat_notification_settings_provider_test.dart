import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngy_app/providers/chat_manager_new.dart';
import 'package:ngy_app/providers/chat_notification_settings_provider.dart';
import 'package:ngy_app/services/fcm_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final String nilay = ChatManager.chatOfficeIds.first;
  final String secondAdmin =
      ChatManager.adminIds.difference(ChatManager.chatOfficeIds).first;
  const String client = 'danisan-1';
  const String mutedField = 'chatMutedFcmTokens';

  late FakeFirebaseFirestore db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
    await db.collection('users').doc(nilay).set({
      'name': 'Nilay',
      'fcmToken': 'mac',
      'fcmTokens': ['tel', 'mac'],
    });
  });

  ChatNotificationSettingsProvider settings({
    String? Function()? currentUid,
    Future<String?> Function()? token,
    bool supported = true,
    Duration writeTimeout = const Duration(seconds: 5),
  }) =>
      ChatNotificationSettingsProvider(
        db: db,
        currentUid: currentUid ?? () => nilay,
        deviceToken: token ?? () async => 'mac',
        fcmSupported: supported,
        writeTimeout: writeTimeout,
      );

  DocumentReference<Map<String, dynamic>> userDoc(String uid) =>
      db.collection('users').doc(uid);

  Future<Map<String, dynamic>> dataOf(String uid) async =>
      (await userDoc(uid).get()).data()!;

  Future<void> applyUpdate(String uid, Map<String, Object>? update) async {
    if (update != null) await userDoc(uid).update(update);
  }

  group('anahtar kimlere sunulur', () {
    test('admin hesaplarına ve FCM olan cihazlara sunulur', () {
      expect(settings().canMuteOnThisDevice(nilay), isTrue);
      expect(settings().canMuteOnThisDevice(secondAdmin), isTrue);
    });

    test('danışana sunulmaz', () {
      expect(settings().canMuteOnThisDevice(client), isFalse);
    });

    test('FCM olmayan cihazda (Windows, Linux) admin\'e de sunulmaz', () {
      expect(settings(supported: false).canMuteOnThisDevice(nilay), isFalse);
    });
  });

  group('bu cihazda kapatma ve açma', () {
    test('kapatınca tercih cihaza, cihazın token\'ı listeye yazılır', () async {
      final ChatNotificationSettingsProvider s = settings();

      expect(await s.isMutedOnThisDevice(), isFalse);
      expect(await s.setMutedOnThisDevice(true), isTrue);

      expect(await s.isMutedOnThisDevice(), isTrue);
      final Map<String, dynamic> data = await dataOf(nilay);
      expect(data[mutedField], ['mac']);
      expect(data['fcmTokens'], ['tel', 'mac']);
      expect(data['fcmToken'], 'mac');
    });

    test('açınca yalnızca bu cihaz listeden çıkar, diğeri kalır', () async {
      await userDoc(nilay).update({
        mutedField: ['tel', 'mac'],
      });
      SharedPreferences.setMockInitialValues(
          {FcmService.chatMutedKey(nilay): true});
      final ChatNotificationSettingsProvider s = settings();
      expect(await s.isMutedOnThisDevice(), isTrue);

      expect(await s.setMutedOnThisDevice(false), isTrue);

      expect(await s.isMutedOnThisDevice(), isFalse);
      expect((await dataOf(nilay))[mutedField], ['tel']);
    });

    test('aynı ayar iki kez yapılınca liste tekrarlanmaz', () async {
      await settings().setMutedOnThisDevice(true);
      await settings().setMutedOnThisDevice(true);

      expect((await dataOf(nilay))[mutedField], ['mac']);
    });

    test('kapat-aç-kapat sırasında liste son duruma uyar', () async {
      final ChatNotificationSettingsProvider s = settings();
      await s.setMutedOnThisDevice(true);
      await s.setMutedOnThisDevice(false);
      expect((await dataOf(nilay))[mutedField], isEmpty);
      expect(await s.isMutedOnThisDevice(), isFalse);

      await s.setMutedOnThisDevice(true);
      expect((await dataOf(nilay))[mutedField], ['mac']);
      expect(await s.isMutedOnThisDevice(), isTrue);
    });

    test('tercih hesap başına tutulur', () async {
      await settings().setMutedOnThisDevice(true);

      expect(
          await settings(currentUid: () => secondAdmin).isMutedOnThisDevice(),
          isFalse);
      expect(await settings().isMutedOnThisDevice(), isTrue);
    });

    test('uygulama yeniden açılınca kaydedilen tercih okunur', () async {
      SharedPreferences.setMockInitialValues(
          {FcmService.chatMutedKey(nilay): true});

      expect(await settings().isMutedOnThisDevice(), isTrue);
    });

    test('oturum yokken tercih kapalı sayılır', () async {
      expect(await settings(currentUid: () => null).isMutedOnThisDevice(),
          isFalse);
    });
  });

  group('sunucuya iletilemezse', () {
    test('token alınamazsa tercih kaydedilir, sunucuya yazılmaz', () async {
      final ChatNotificationSettingsProvider s =
          settings(token: () async => null);

      expect(await s.setMutedOnThisDevice(true), isFalse);

      expect(await s.isMutedOnThisDevice(), isTrue);
      expect((await dataOf(nilay)).containsKey(mutedField), isFalse);
    });

    test('token hata verirse tercih kaydedilir, false döner', () async {
      final ChatNotificationSettingsProvider s =
          settings(token: () async => throw Exception('apns-token-not-set'));

      expect(await s.setMutedOnThisDevice(true), isFalse);

      expect(await s.isMutedOnThisDevice(), isTrue);
      expect((await dataOf(nilay)).containsKey(mutedField), isFalse);
    });

    test('token gelmezse süre dolunca beklemeden döner', () async {
      final Completer<String?> never = Completer<String?>();
      final ChatNotificationSettingsProvider s = settings(
        token: () => never.future,
        writeTimeout: const Duration(milliseconds: 50),
      );
      final Stopwatch stopwatch = Stopwatch()..start();

      expect(await s.setMutedOnThisDevice(true), isFalse);

      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(await s.isMutedOnThisDevice(), isTrue);
    });

    test('kullanıcı kaydına yazılamazsa false döner, tercih kalır', () async {
      final ChatNotificationSettingsProvider s =
          settings(currentUid: () => secondAdmin);

      expect(await s.setMutedOnThisDevice(true), isFalse);

      expect(await s.isMutedOnThisDevice(), isTrue);
      expect((await userDoc(secondAdmin).get()).exists, isFalse);
    });
  });

  group('kaydedilemeyen durumlar', () {
    test('oturum yoksa, danışansa ya da cihazda FCM yoksa hata verir',
        () async {
      await expectLater(
          settings(currentUid: () => null).setMutedOnThisDevice(true),
          throwsStateError);
      await expectLater(
          settings(currentUid: () => client).setMutedOnThisDevice(true),
          throwsStateError);
      await expectLater(settings(supported: false).setMutedOnThisDevice(true),
          throwsStateError);

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
      expect((await dataOf(nilay)).containsKey(mutedField), isFalse);
    });
  });

  group('token kaydı ve uygulama içi bantla birlikte', () {
    test('FcmService bu cihazın tercihini aynı yerden okur', () async {
      await settings().setMutedOnThisDevice(true);
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      expect(FcmService.isChatMutedIn(prefs, nilay), isTrue);
      expect(FcmService.isChatMutedIn(prefs, secondAdmin), isFalse);
      expect(FcmService.isChatMutedIn(prefs, null), isFalse);
      expect(FcmService.isChatMutedIn(null, nilay), isFalse);
    });

    test('çevrimdışı kapatılan cihaz sonraki açılışta listeye eklenir',
        () async {
      expect(await settings(token: () async => null).setMutedOnThisDevice(true),
          isFalse);
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      await applyUpdate(
        nilay,
        FcmService.tokenSaveUpdate(nilay, 'mac', await dataOf(nilay),
            chatMuted: FcmService.isChatMutedIn(prefs, nilay)),
      );

      expect((await dataOf(nilay))[mutedField], ['mac']);
    });

    test('çevrimdışı açılan cihaz sonraki açılışta listeden çıkar', () async {
      await settings().setMutedOnThisDevice(true);
      expect(
          await settings(token: () async => null).setMutedOnThisDevice(false),
          isFalse);
      expect((await dataOf(nilay))[mutedField], ['mac']);
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      await applyUpdate(
        nilay,
        FcmService.tokenSaveUpdate(nilay, 'mac', await dataOf(nilay),
            chatMuted: FcmService.isChatMutedIn(prefs, nilay)),
      );

      expect((await dataOf(nilay))[mutedField], isEmpty);
    });

    test(
        'çıkışta cihaz listeden çıkar, tercih cihazda kalır; yeniden '
        'girişte liste düzelir', () async {
      await settings().setMutedOnThisDevice(true);

      await applyUpdate(nilay,
          FcmService.tokenRemovalUpdate(nilay, 'mac', await dataOf(nilay)));
      Map<String, dynamic> data = await dataOf(nilay);
      expect(data[mutedField], isEmpty);
      expect(data['fcmTokens'], ['tel']);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(FcmService.isChatMutedIn(prefs, nilay), isTrue);

      await applyUpdate(
        nilay,
        FcmService.tokenSaveUpdate(nilay, 'mac', await dataOf(nilay),
            chatMuted: FcmService.isChatMutedIn(prefs, nilay)),
      );
      data = await dataOf(nilay);
      expect(data[mutedField], ['mac']);
      expect(data['fcmTokens'], ['tel', 'mac']);
    });

    test('tercihi hiç değiştirilmemiş cihaz için listeye dokunulmaz', () async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      expect(
        FcmService.tokenSaveUpdate(nilay, 'mac', await dataOf(nilay),
            chatMuted: FcmService.isChatMutedIn(prefs, nilay)),
        isNull,
      );
    });
  });
}
