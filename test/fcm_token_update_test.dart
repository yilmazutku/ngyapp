import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngy_app/providers/chat_manager_new.dart';
import 'package:ngy_app/services/fcm_service.dart';

void main() {
  const String client = 'danisan-1';
  final String nilay = FcmService.multiDeviceUids.first;

  late FakeFirebaseFirestore db;

  setUp(() => db = FakeFirebaseFirestore());

  DocumentReference<Map<String, dynamic>> userDoc(String uid) =>
      db.collection('users').doc(uid);

  Future<Map<String, dynamic>> dataOf(String uid) async =>
      (await userDoc(uid).get()).data()!;

  /// Uygulamanın girişte yaptığı gibi: kayıt okunur, gerekirse güncellenir.
  Future<Map<String, Object>?> save(
    String uid,
    String token, {
    bool? chatMuted,
  }) async {
    final Map<String, Object>? update = FcmService.tokenSaveUpdate(
        uid, token, await dataOf(uid),
        chatMuted: chatMuted);
    if (update != null) await userDoc(uid).update(update);
    return update;
  }

  /// Uygulamanın çıkışta yaptığı gibi; [offline] ise kayıt okunamamıştır.
  Future<void> logout(String uid, String token, {bool offline = false}) async {
    if (offline) {
      await userDoc(uid).set(
        FcmService.tokenRemovalUpdate(uid, token, null)!,
        SetOptions(merge: true),
      );
      return;
    }
    final Map<String, Object>? update =
        FcmService.tokenRemovalUpdate(uid, token, await dataOf(uid));
    if (update != null) await userDoc(uid).update(update);
  }

  group('tek jetonlu hesap', () {
    setUp(() => userDoc(client).set({'name': 'Ayşe'}));

    test('en son giren cihazın jetonu yazılır, liste tutulmaz', () async {
      await save(client, 'tel');
      await save(client, 'tablet');

      final Map<String, dynamic> data = await dataOf(client);
      expect(data['fcmToken'], 'tablet');
      expect(data.containsKey('fcmTokens'), isFalse);
      expect(await save(client, 'tablet'), isNull);
    });

    test('çıkışta yalnızca kayıttaki jeton bu cihazınsa silinir', () async {
      await save(client, 'tablet');

      await logout(client, 'tel');
      expect((await dataOf(client))['fcmToken'], 'tablet');

      await logout(client, 'tablet');
      expect((await dataOf(client)).containsKey('fcmToken'), isFalse);
    });

    test('çevrimdışı çıkış eskisi gibi yalnızca jetonu siler', () {
      expect(FcmService.tokenRemovalUpdate(client, 'tel', null)!.keys,
          ['fcmToken']);
    });
  });

  group('birden çok cihazlı hesap (Nilay)', () {
    setUp(() => userDoc(nilay).set({'name': 'Nilay'}));

    test('her cihaz listeye eklenir, fcmToken en son gireni tutar', () async {
      await save(nilay, 'tel');
      await save(nilay, 'tablet');

      final Map<String, dynamic> data = await dataOf(nilay);
      expect(data['fcmTokens'], ['tel', 'tablet']);
      expect(data['fcmToken'], 'tablet');
    });

    test('açılan cihaz zaten kayıtlıysa liste tekrarlanmaz', () async {
      await save(nilay, 'tel');
      await save(nilay, 'tablet');

      expect(await save(nilay, 'tablet'), isNull);
      await save(nilay, 'tel');

      final Map<String, dynamic> data = await dataOf(nilay);
      expect(data['fcmTokens'], ['tel', 'tablet']);
      expect(data['fcmToken'], 'tel');
    });

    test('eski sürümün yazdığı tek jeton, cihaz güncellenince listeye girer',
        () async {
      await userDoc(nilay).update({'fcmToken': 'eski-surum'});

      await save(nilay, 'eski-surum');

      final Map<String, dynamic> data = await dataOf(nilay);
      expect(data['fcmTokens'], ['eski-surum']);
      expect(data['fcmToken'], 'eski-surum');
    });

    test('çıkışta yalnızca o cihaz listeden çıkar', () async {
      await save(nilay, 'tel');
      await save(nilay, 'tablet');

      await logout(nilay, 'tel');
      Map<String, dynamic> data = await dataOf(nilay);
      expect(data['fcmTokens'], ['tablet']);
      expect(data['fcmToken'], 'tablet');

      await logout(nilay, 'tablet');
      data = await dataOf(nilay);
      expect(data['fcmTokens'], isEmpty);
      expect(data.containsKey('fcmToken'), isFalse);
    });

    test('kayıtlı olmayan cihazdan çıkış kayda dokunmaz', () async {
      await save(nilay, 'tel');

      expect(
        FcmService.tokenRemovalUpdate(nilay, 'baska', await dataOf(nilay)),
        isNull,
      );
    });

    test('çevrimdışı çıkış bu cihazı listeden ve son cihaz alanından çıkarır',
        () async {
      await save(nilay, 'tel');
      await save(nilay, 'tablet');

      await logout(nilay, 'tablet', offline: true);

      final Map<String, dynamic> data = await dataOf(nilay);
      expect(data['fcmTokens'], ['tel']);
      expect(data.containsKey('fcmToken'), isFalse);
    });
  });

  group('sohbet bildirimlerini yalnızca bir cihazda kapatma', () {
    final String secondAdmin =
        ChatManager.adminIds.difference(ChatManager.chatOfficeIds).first;

    setUp(() async {
      await userDoc(nilay).set({'name': 'Nilay'});
      await userDoc(secondAdmin).set({'name': 'Admin'});
    });

    test('kapatılan cihazın jetonu listeye girer, diğer cihazınki girmez',
        () async {
      await save(nilay, 'tel', chatMuted: false);
      await save(nilay, 'mac', chatMuted: true);

      final Map<String, dynamic> data = await dataOf(nilay);
      expect(data['fcmTokens'], ['tel', 'mac']);
      expect(data['chatMutedFcmTokens'], ['mac']);
    });

    test('cihaz zaten kapalı olarak kayıtlıysa yeniden yazılmaz', () async {
      await save(nilay, 'mac', chatMuted: true);

      expect(await save(nilay, 'mac', chatMuted: true), isNull);
    });

    test('bildirimleri yeniden açılan cihaz listeden çıkar', () async {
      await save(nilay, 'tel', chatMuted: true);
      await save(nilay, 'mac', chatMuted: true);

      await save(nilay, 'mac', chatMuted: false);

      final Map<String, dynamic> data = await dataOf(nilay);
      expect(data['chatMutedFcmTokens'], ['tel']);
      expect(data['fcmTokens'], ['tel', 'mac']);
    });

    test('jetonu yenilenen kapalı cihazın yeni jetonu da listeye girer',
        () async {
      await save(nilay, 'mac', chatMuted: true);
      await save(nilay, 'mac-yeni', chatMuted: true);

      expect((await dataOf(nilay))['chatMutedFcmTokens'], contains('mac-yeni'));
    });

    test('tek jetonlu admin de kendi cihazında kapatabilir', () async {
      await save(secondAdmin, 'tel', chatMuted: true);

      final Map<String, dynamic> data = await dataOf(secondAdmin);
      expect(data['fcmToken'], 'tel');
      expect(data['chatMutedFcmTokens'], ['tel']);
    });

    test('danışanın kaydına liste yazılmaz', () {
      expect(
        FcmService.tokenSaveUpdate(client, 'tel', {'name': 'Ayşe'},
            chatMuted: true),
        {'fcmToken': 'tel'},
      );
      expect(
        FcmService.tokenSaveUpdate(
          client,
          'tel',
          {
            'fcmToken': 'tel',
            'chatMutedFcmTokens': ['tel'],
          },
          chatMuted: false,
        ),
        isNull,
      );
    });

    test('cihazın tercihi okunamazsa listeye dokunulmaz', () async {
      await save(nilay, 'mac', chatMuted: true);

      expect(await save(nilay, 'mac'), isNull);
      expect((await dataOf(nilay))['chatMutedFcmTokens'], ['mac']);
    });

    test('kayıt okunamazsa kapalı cihaz yine listeye eklenir', () {
      expect(
        FcmService.tokenSaveUpdate(nilay, 'mac', null, chatMuted: true)!.keys,
        containsAll(['fcmToken', 'fcmTokens', 'chatMutedFcmTokens']),
      );
      expect(
        FcmService.tokenSaveUpdate(nilay, 'mac', null, chatMuted: false)!.keys,
        isNot(contains('chatMutedFcmTokens')),
      );
    });

    test('çıkışta cihaz listeden de çıkar, diğer cihazınki kalır', () async {
      await save(nilay, 'tel', chatMuted: true);
      await save(nilay, 'mac', chatMuted: true);

      await logout(nilay, 'tel');

      final Map<String, dynamic> data = await dataOf(nilay);
      expect(data['fcmTokens'], ['mac']);
      expect(data['chatMutedFcmTokens'], ['mac']);
    });

    test('çevrimdışı çıkış listeye dokunmaz', () {
      expect(FcmService.tokenRemovalUpdate(nilay, 'tel', null)!.keys,
          ['fcmToken', 'fcmTokens']);
    });
  });

  group('iOS: jeton kaydı Apple jetonunu (APNs) bekler', () {
    late int reads;
    late bool done;
    String? apnsToken;

    setUp(() {
      reads = 0;
      done = false;
      apnsToken = null;
    });

    void startWaiting() => unawaited(FcmService.waitForApnsToken(() async {
          reads++;
          return apnsToken;
        }).then((_) => done = true));

    testWidgets('hazırsa beklemez', (tester) async {
      apnsToken = 'apns';
      startWaiting();
      await tester.pump();
      expect(done, isTrue);
      expect(reads, 1);
    });

    testWidgets('açılıştan sonra gelirse gelene kadar bekler', (tester) async {
      startWaiting();
      await tester.pump(const Duration(seconds: 5));
      expect(done, isFalse);

      apnsToken = 'apns';
      await tester.pump(const Duration(seconds: 1));
      expect(done, isTrue);
    });

    testWidgets('hiç gelmezse sonsuza kadar beklemez', (tester) async {
      startWaiting();
      await tester.pump(const Duration(minutes: 1));
      expect(done, isTrue);
    });
  });
}
