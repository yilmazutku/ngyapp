import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngy_app/pages/profile_page.dart';
import 'package:ngy_app/providers/chat_manager_new.dart';
import 'package:ngy_app/providers/chat_notification_settings_provider.dart';
import 'package:ngy_app/services/fcm_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final String nilay = ChatManager.chatOfficeIds.first;
  const String client = 'danisan-1';
  const String switchTitle = 'Sohbet Bildirimleri (Bu Cihaz)';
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
  }) =>
      ChatNotificationSettingsProvider(
        db: db,
        currentUid: currentUid ?? () => nilay,
        deviceToken: token ?? () async => 'mac',
        fcmSupported: supported,
      );

  Future<void> pumpProfile(
    WidgetTester tester, {
    required String uid,
    required ChatNotificationSettingsProvider chatSettings,
  }) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<ChatNotificationSettingsProvider>.value(
        value: chatSettings,
        child: MaterialApp(
          home: ProfilePage(key: UniqueKey(), userId: uid),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder chatSwitch() => find.widgetWithText(SwitchListTile, switchTitle);

  bool chatSwitchValue(WidgetTester tester) =>
      tester.widget<SwitchListTile>(chatSwitch()).value;

  Future<Object?> mutedList() async =>
      (await db.collection('users').doc(nilay).get()).data()![mutedField];

  Future<bool> mutedOnDevice() async =>
      FcmService.isChatMutedIn(await SharedPreferences.getInstance(), nilay);

  testWidgets('danışana sohbet bildirimi anahtarı gösterilmez',
      (WidgetTester tester) async {
    await pumpProfile(tester,
        uid: client, chatSettings: settings(currentUid: () => client));

    expect(find.text('Duyuru Bildirimleri'), findsOneWidget);
    expect(find.text(switchTitle), findsNothing);
  });

  testWidgets('FCM olmayan cihazda (Windows, Linux) admin\'e de gösterilmez',
      (WidgetTester tester) async {
    await pumpProfile(tester,
        uid: nilay, chatSettings: settings(supported: false));

    expect(find.text('Duyuru Bildirimleri'), findsOneWidget);
    expect(find.text(switchTitle), findsNothing);
  });

  testWidgets('admin\'e diğer bildirim anahtarlarının altında, açık gösterilir',
      (WidgetTester tester) async {
    await pumpProfile(tester, uid: nilay, chatSettings: settings());

    expect(chatSwitch(), findsOneWidget);
    expect(chatSwitchValue(tester), isTrue);
    expect(
      tester.getTopLeft(find.text(switchTitle)).dy,
      greaterThan(tester.getTopLeft(find.text('Duyuru Bildirimleri')).dy),
    );
  });

  testWidgets(
      'kapatınca "Kaydediliyor..." ve bilgi gösterilir; anahtar kapanır, '
      'bu cihaz listeye girer', (WidgetTester tester) async {
    final Completer<String?> token = Completer<String?>();
    await pumpProfile(tester,
        uid: nilay, chatSettings: settings(token: () => token.future));

    await tester.tap(chatSwitch());
    await tester.pump();
    expect(find.text('Kaydediliyor...'), findsOneWidget);
    expect(chatSwitchValue(tester), isTrue);

    token.complete('mac');
    await tester.pumpAndSettle();

    expect(find.text('Kaydediliyor...'), findsNothing);
    expect(find.textContaining('Bu cihazda sohbet bildirimleri kapatıldı'),
        findsOneWidget);
    expect(find.textContaining('internet bağlantısı'), findsNothing);
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();

    expect(chatSwitchValue(tester), isFalse);
    expect(await mutedList(), ['mac']);
    expect(await mutedOnDevice(), isTrue);
  });

  testWidgets('kapalıyken açınca bilgi gösterilir, cihaz listeden çıkar',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(
        {FcmService.chatMutedKey(nilay): true});
    await db.collection('users').doc(nilay).update({
      mutedField: ['mac'],
    });
    await pumpProfile(tester, uid: nilay, chatSettings: settings());
    expect(chatSwitchValue(tester), isFalse);

    await tester.tap(chatSwitch());
    await tester.pumpAndSettle();

    expect(find.text('Bu cihazda sohbet bildirimleri açıldı.'), findsOneWidget);
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    expect(chatSwitchValue(tester), isTrue);
    expect(await mutedList(), isEmpty);
    expect(await mutedOnDevice(), isFalse);
  });

  testWidgets(
      'sunucuya iletilemezse bağlantı notu gösterilir, ayar cihazda kalır',
      (WidgetTester tester) async {
    await pumpProfile(tester,
        uid: nilay, chatSettings: settings(token: () async => null));

    await tester.tap(chatSwitch());
    await tester.pumpAndSettle();

    expect(find.textContaining('Bu cihazda sohbet bildirimleri kapatıldı'),
        findsOneWidget);
    expect(find.textContaining('internet bağlantısı gelince geçerli olacak'),
        findsOneWidget);
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    expect(chatSwitchValue(tester), isFalse);
    expect(await mutedOnDevice(), isTrue);
    expect(await mutedList(), isNull);
  });

  testWidgets('kaydedilemezse hata gösterilir, anahtar değişmez',
      (WidgetTester tester) async {
    String? uid = nilay;
    await pumpProfile(tester,
        uid: nilay, chatSettings: settings(currentUid: () => uid));
    uid = null;

    await tester.tap(chatSwitch());
    await tester.pumpAndSettle();

    expect(find.text('Hata'), findsOneWidget);
    expect(find.text('Ayar kaydedilemedi. Lütfen tekrar deneyiniz.'),
        findsOneWidget);
    expect(find.text('Kaydediliyor...'), findsNothing);
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    expect(chatSwitchValue(tester), isTrue);
    expect(await mutedOnDevice(), isFalse);
    expect(await mutedList(), isNull);
  });

  testWidgets('sayfa yeniden açılınca kaydedilen durum görünür',
      (WidgetTester tester) async {
    final ChatNotificationSettingsProvider chatSettings = settings();
    await pumpProfile(tester, uid: nilay, chatSettings: chatSettings);
    await tester.tap(chatSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();

    await pumpProfile(tester, uid: nilay, chatSettings: chatSettings);

    expect(chatSwitchValue(tester), isFalse);
  });
}
