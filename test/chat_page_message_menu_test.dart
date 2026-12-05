import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ngy_app/models/meal_model.dart';
import 'package:ngy_app/pages/chat_page_new.dart';
import 'package:ngy_app/providers/chat_manager_new.dart';
import 'package:ngy_app/providers/meal_state_and_upload_manager.dart';
import 'package:ngy_app/services/ios_app_on_mac.dart';
import 'package:ngy_app/services/meal_photo_loader.dart';
import 'package:ngy_app/widgets/chat/chat_bubble_style.dart';
import 'package:ngy_app/widgets/chat/message_actions_sheet.dart';
import 'package:ngy_app/widgets/chat/message_menu_arrow.dart';
import 'package:ngy_app/widgets/full_screen_image_page.dart';
import 'package:ngy_app/widgets/meal_thumbnail_image.dart';
import 'package:ngy_app/widgets/reaction_badge.dart';
import 'package:provider/provider.dart';

import 'paged_chat_fake.dart';

const String _clientUid = 'danisan-1';
const String _officeText = 'Bugün iki litre su içmeyi unutmayın';
const String _clientText = 'Tamamdır, öğlen fotoğraf atarım';
const List<String> _albumIds = <String>['p0', 'p1', 'p2', 'p3'];
const String _singlePhotoId = 'p9';

final String _officeUid = ChatManager.chatOfficeIds.first;
final DateTime _start = DateTime.now().subtract(const Duration(hours: 2));

class _RecordingMealManager extends MealManager {
  final List<String> deleted = <String>[];

  @override
  Future<void> deleteChatMealPhoto({
    required String userId,
    required String imageUrl,
    Meals? fallbackMeal,
    DateTime? fallbackDate,
  }) async {
    deleted.add(imageUrl);
  }
}

Future<void> _addMessage(
  FakeFirebaseFirestore db,
  String id, {
  required int minute,
  required String senderId,
  String? text,
  bool photo = false,
  Map<String, dynamic>? replyTo,
}) {
  final Timestamp at =
      Timestamp.fromDate(_start.add(Duration(minutes: minute)));
  return db
      .collection('chats')
      .doc(_clientUid)
      .collection('messages')
      .doc(id)
      .set({
    'chatId': _clientUid,
    'senderId': senderId,
    if (text != null) 'text': text,
    if (photo) 'imageUrl': 'https://x/$id.jpg',
    if (photo) 'thumbUrl': 'https://x/${id}_thumb.jpg',
    if (replyTo != null) 'replyTo': replyTo,
    'createdAt': at,
    'clientCreatedAt': at,
  });
}

Future<void> _seed(FakeFirebaseFirestore db) async {
  await _addMessage(db, 'o1',
      minute: 0, senderId: _officeUid, text: _officeText);
  await _addMessage(db, 'c1',
      minute: 1, senderId: _clientUid, text: _clientText);
  for (int i = 0; i < _albumIds.length; i++) {
    await _addMessage(db, _albumIds[i],
        minute: 10 + i, senderId: _clientUid, text: 'Öğün: Öğle', photo: true);
  }
  await _addMessage(db, _singlePhotoId,
      minute: 30, senderId: _clientUid, text: 'Öğün: Akşam', photo: true);
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  const MethodChannel platformInfo = MethodChannel('ngy_app/platform_info');

  Future<void> setIosAppOnMac(bool value) async {
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        platformInfo, (MethodCall call) async => value);
    await loadIosAppOnMac();
    messenger.setMockMethodCallHandler(platformInfo, null);
  }

  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<FakeFirebaseFirestore> pumpChat(
    WidgetTester tester, {
    required String viewerUid,
    bool onMac = false,
    MealManager? mealManager,
  }) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await setIosAppOnMac(onMac);
    addTearDown(() => setIosAppOnMac(false));

    MealPhotoLoader.instance
      ..client = MockClient((request) async => http.Response('', 404))
      ..cacheDirectory = null;

    final FakeFirebaseFirestore db = FakeFirebaseFirestore();
    await tester.runAsync(() => _seed(db));
    final PagedFakeChat chat = PagedFakeChat(db, currentUid: viewerUid);
    addTearDown(chat.dispose);

    final bool office = viewerUid != _clientUid;
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<ChatManager>.value(value: chat),
        ChangeNotifierProvider<MealManager>.value(
          value: mealManager ?? _RecordingMealManager(),
        ),
      ],
      child: MaterialApp(
        home: ChatPage(
          overrideChatId: office ? _clientUid : null,
          userDisplayName: office ? 'Ayşe Yılmaz' : null,
        ),
      ),
    ));
    await settle(tester);
    return db;
  }

  Future<Map<String, String>> reactionsOf(
    WidgetTester tester,
    FakeFirebaseFirestore db,
    String messageId,
  ) async {
    final DocumentSnapshot<Map<String, dynamic>>? doc = await tester.runAsync(
      () => db
          .collection('chats')
          .doc(_clientUid)
          .collection('messages')
          .doc(messageId)
          .get(),
    );
    final Object? reactions = doc?.data()?['reactions'];
    if (reactions is! Map) return <String, String>{};
    return reactions
        .map((key, value) => MapEntry(key as String, value as String));
  }

  Finder thumbnailOf(String messageId) => find.byWidgetPredicate((widget) =>
      widget is MealThumbnailImage &&
      widget.url == 'https://x/${messageId}_thumb.jpg');

  Finder popupItem(String label) =>
      find.widgetWithText(PopupMenuItem<Object>, label);

  final Finder anyPopupItem =
      find.byWidgetPredicate((widget) => widget is PopupMenuItem);

  Future<void> rightClick(WidgetTester tester, Finder target) async {
    await tester.tapAt(
      tester.getCenter(target),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await settle(tester);
  }

  Future<void> holdMouse(WidgetTester tester, Finder target) async {
    final TestGesture press = await tester.startGesture(
      tester.getCenter(target),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await press.up();
    await settle(tester);
  }

  Future<void> pickEmoji(WidgetTester tester, String emoji) async {
    await tester.tap(find.text(emoji).last);
    await settle(tester);
  }

  final Finder menuArrow = find.byWidgetPredicate((widget) =>
      widget is Semantics && widget.properties.label == kMessageMenuLabel);

  Future<TestGesture> hoverOver(WidgetTester tester, Finder target) async {
    final TestGesture mouse =
        await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(target));
    await settle(tester);
    return mouse;
  }

  int nextClickDevice = 100;

  Future<void> macClick(
    WidgetTester tester,
    TestGesture mouse,
    Finder target,
  ) async {
    final Offset at = tester.getCenter(target);
    await mouse.moveTo(at);
    await settle(tester);
    final int device = nextClickDevice++;
    final TestGesture click = TestGesture(
      dispatcher: tester.sendEventToBinding,
      kind: PointerDeviceKind.mouse,
      device: device,
      pointer: device,
    );
    await click.addPointer(location: at);
    await click.down(at);
    await click.up();
    await click.removePointer();
    await settle(tester);
  }

  Future<void> desktopClick(
    WidgetTester tester,
    TestGesture mouse,
    Finder target,
  ) async {
    final Offset at = tester.getCenter(target);
    await mouse.moveTo(at);
    await settle(tester);
    await mouse.down(at);
    await mouse.up();
    await settle(tester);
  }

  Finder arrowAround(Finder content) =>
      find.ancestor(of: content, matching: find.byType(MessageMenuArrow));

  void expectMenuBelow(WidgetTester tester, Rect arrow) {
    final Rect first = tester.getRect(popupItem('Yanıtla'));
    final double screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(first.top, greaterThanOrEqualTo(arrow.bottom));
    if (arrow.left < screenWidth - arrow.right) {
      expect(first.left, moreOrLessEquals(arrow.left));
    } else {
      expect(first.right, moreOrLessEquals(arrow.right));
    }
  }

  List<String> popupLabels(WidgetTester tester) {
    final List<PopupMenuItem<Object>> items = tester
        .widgetList<PopupMenuItem<Object>>(
            find.byWidgetPredicate((widget) => widget is PopupMenuItem<Object>))
        .toList();
    return <String>[
      for (final PopupMenuItem<Object> item in items)
        ((item.child as Text?)?.data) ?? '',
    ];
  }

  group('Mac\'teki iPad uygulaması', () {
    final TargetPlatformVariant ios =
        TargetPlatformVariant.only(TargetPlatform.iOS);

    testWidgets('danışan ofisin yazısına sağ tıklayıp ifade bırakır',
        (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _clientUid, onMac: true);

      await rightClick(tester, find.text(_officeText));
      expect(popupLabels(tester),
          <String>['Yanıtla', kMessageReactLabel, 'Mesajı Kopyala']);
      expect(find.byType(BottomSheet), findsNothing);

      await tester.tap(popupItem(kMessageReactLabel));
      await settle(tester);
      expect(anyPopupItem, findsNothing);

      await pickEmoji(tester, '❤️');
      expect(await reactionsOf(tester, db, 'o1'),
          <String, String>{_clientUid: '❤️'});
      expect(find.byType(ReactionBadge), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: ios);

    testWidgets('kendi yazısında "İfade Bırak" yok; "Mesajı Kopyala" panoya '
        'yazar', (tester) async {
      final List<String?> clipboard = <String?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard.add((call.arguments as Map)['text'] as String?);
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _clientUid, onMac: true);

      await rightClick(tester, find.text(_clientText));
      expect(popupLabels(tester), <String>['Yanıtla', 'Mesajı Kopyala']);

      await tester.tap(popupItem('Mesajı Kopyala'));
      await settle(tester);
      expect(clipboard, <String?>[_clientText]);
      expect(await reactionsOf(tester, db, 'c1'), isEmpty);
    }, variant: ios);

    testWidgets('"Yanıtla" mesajı yanıt şeridine alır', (tester) async {
      await pumpChat(tester, viewerUid: _clientUid, onMac: true);
      expect(find.text(_officeText), findsOneWidget);

      await rightClick(tester, find.text(_officeText));
      await tester.tap(popupItem('Yanıtla'));
      await settle(tester);

      expect(find.text(_officeText), findsNWidgets(2));
    }, variant: ios);

    testWidgets('ofis albümdeki tek bir fotoğrafa sağ tıklayıp ifade bırakır',
        (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _officeUid, onMac: true);
      expect(thumbnailOf('p1'), findsOneWidget);

      await rightClick(tester, thumbnailOf('p1'));
      expect(popupLabels(tester), <String>[
        'Yanıtla',
        kMessageReactLabel,
        "Öğün Fotoğrafları'nda göster",
      ]);

      await tester.tap(popupItem(kMessageReactLabel));
      await settle(tester);
      await pickEmoji(tester, '👍');

      expect(await reactionsOf(tester, db, 'p1'),
          <String, String>{_officeUid: '👍'});
      for (final String id in _albumIds.where((id) => id != 'p1')) {
        expect(await reactionsOf(tester, db, id), isEmpty, reason: id);
      }
      expect(find.byType(ReactionBadge), findsOneWidget);
    }, variant: ios);

    testWidgets('tek fotoğrafa bırakılan ifade aynı ifade seçilince kalkar',
        (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _officeUid, onMac: true);

      await rightClick(tester, thumbnailOf(_singlePhotoId));
      await tester.tap(popupItem(kMessageReactLabel));
      await settle(tester);
      await pickEmoji(tester, '😂');
      expect(await reactionsOf(tester, db, _singlePhotoId),
          <String, String>{_officeUid: '😂'});

      await rightClick(tester, thumbnailOf(_singlePhotoId));
      await tester.tap(popupItem(kMessageReactLabel));
      await settle(tester);
      await pickEmoji(tester, '😂');
      expect(await reactionsOf(tester, db, _singlePhotoId), isEmpty);
    }, variant: ios);

    testWidgets('"…" ile bütün ifadeler açılır, listeden seçilen kaydedilir',
        (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _clientUid, onMac: true);

      await rightClick(tester, find.text(_officeText));
      await tester.tap(popupItem(kMessageReactLabel));
      await settle(tester);
      expect(find.text('🥗'), findsNothing);

      await tester.tap(find.byTooltip('Tüm ifadeler'));
      await settle(tester);
      await pickEmoji(tester, '🥗');
      expect(await reactionsOf(tester, db, 'o1'),
          <String, String>{_clientUid: '🥗'});
    }, variant: ios);

    testWidgets('fareyle basılı tutmak da menüyü açar', (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _clientUid, onMac: true);

      await holdMouse(tester, find.text(_officeText));
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(anyPopupItem, findsNothing);

      await pickEmoji(tester, '🙏');
      expect(await reactionsOf(tester, db, 'o1'),
          <String, String>{_clientUid: '🙏'});
    }, variant: ios);
  });

  testWidgets('iPhone, iPad ve Android\'de sağ tık menü açmaz; uzun basınca '
      'açılan menüden ifade bırakılır', (tester) async {
    final FakeFirebaseFirestore db =
        await pumpChat(tester, viewerUid: _clientUid);

    await rightClick(tester, find.text(_officeText));
    expect(anyPopupItem, findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    await rightClick(tester, thumbnailOf(_singlePhotoId));
    expect(anyPopupItem, findsNothing);

    await tester.longPress(find.text(_officeText));
    await settle(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    await pickEmoji(tester, '😮');
    expect(await reactionsOf(tester, db, 'o1'),
        <String, String>{_clientUid: '😮'});
  }, variant: const TargetPlatformVariant(<TargetPlatform>{
    TargetPlatform.iOS,
    TargetPlatform.android,
  }));

  testWidgets('masaüstünde yazıya ve albüm fotoğrafına sağ tıklayıp ifade '
      'bırakılır', (tester) async {
    final FakeFirebaseFirestore db =
        await pumpChat(tester, viewerUid: _officeUid);

    await rightClick(tester, find.text(_clientText));
    expect(find.text(kMessageReactLabel), findsOneWidget);
    await tester.tap(find.text(kMessageReactLabel));
    await settle(tester);
    await pickEmoji(tester, '😢');
    expect(await reactionsOf(tester, db, 'c1'),
        <String, String>{_officeUid: '😢'});

    await rightClick(tester, thumbnailOf('p2'));
    expect(popupLabels(tester), contains(kMessageReactLabel));
    await tester.tap(popupItem(kMessageReactLabel));
    await settle(tester);
    await pickEmoji(tester, '🙏');
    expect(await reactionsOf(tester, db, 'p2'),
        <String, String>{_officeUid: '🙏'});
  }, variant: TargetPlatformVariant.desktop());

  group('Menü oku (Mac\'teki iPad uygulaması)', () {
    final TargetPlatformVariant ios =
        TargetPlatformVariant.only(TargetPlatform.iOS);

    testWidgets('fare gelmeden ok yok; gelince baloncuğun sağ üst köşesinde '
        'belirir, başka mesaja geçince oraya taşınır, çıkınca kaybolur',
        (tester) async {
      await pumpChat(tester, viewerUid: _clientUid, onMac: true);
      expect(find.byType(MessageMenuArrow), findsWidgets);
      expect(menuArrow, findsNothing);

      final TestGesture mouse = await hoverOver(tester, find.text(_officeText));
      expect(menuArrow, findsOneWidget);
      expect(tester.getRect(menuArrow).topRight,
          tester.getRect(arrowAround(find.text(_officeText))).topRight);
      expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);

      await mouse.moveTo(tester.getCenter(find.text(_clientText)));
      await settle(tester);
      expect(menuArrow, findsOneWidget);
      expect(tester.getRect(menuArrow).topRight,
          tester.getRect(arrowAround(find.text(_clientText))).topRight);

      await mouse.moveTo(Offset.zero);
      await settle(tester);
      expect(menuArrow, findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: ios);

    testWidgets('oka tıklayınca menü okun altında açılır, açıkken ok kalır; '
        '"Yanıtla" mesajı yanıt şeridine alır', (tester) async {
      await pumpChat(tester, viewerUid: _clientUid, onMac: true);
      final TestGesture mouse = await hoverOver(tester, find.text(_officeText));
      final Rect arrow = tester.getRect(menuArrow);

      await macClick(tester, mouse, menuArrow);
      expect(popupLabels(tester),
          <String>['Yanıtla', kMessageReactLabel, 'Mesajı Kopyala']);
      expect(find.byType(BottomSheet), findsNothing);
      expectMenuBelow(tester, arrow);
      expect(menuArrow, findsOneWidget);

      await tester.tap(popupItem('Yanıtla'));
      await settle(tester);
      expect(anyPopupItem, findsNothing);
      expect(find.text(_officeText), findsNWidgets(2));
    }, variant: ios);

    testWidgets('mesaja ayrı bir tıklama, fare üzerindeyken oku gizlemez',
        (tester) async {
      await pumpChat(tester, viewerUid: _clientUid, onMac: true);
      final TestGesture mouse = await hoverOver(tester, find.text(_officeText));
      expect(menuArrow, findsOneWidget);

      await macClick(tester, mouse, find.text(_officeText));
      expect(anyPopupItem, findsNothing);
      expect(menuArrow, findsOneWidget);
    }, variant: ios);

    testWidgets('danışan oktan ofisin yazısına ifade bırakır; kendi yazısının '
        'okunda "İfade Bırak" yok', (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _clientUid, onMac: true);

      final TestGesture mouse = await hoverOver(tester, find.text(_officeText));
      await macClick(tester, mouse, menuArrow);
      await tester.tap(popupItem(kMessageReactLabel));
      await settle(tester);
      expect(anyPopupItem, findsNothing);
      await pickEmoji(tester, '❤️');
      expect(await reactionsOf(tester, db, 'o1'),
          <String, String>{_clientUid: '❤️'});
      expect(find.byType(ReactionBadge), findsOneWidget);

      await mouse.moveTo(tester.getCenter(find.text(_clientText)));
      await settle(tester);
      final Rect ownArrow = tester.getRect(menuArrow);
      await macClick(tester, mouse, menuArrow);
      expect(popupLabels(tester), <String>['Yanıtla', 'Mesajı Kopyala']);
      expectMenuBelow(tester, ownArrow);
      await tester.tapAt(Offset.zero);
      await settle(tester);
      expect(await reactionsOf(tester, db, 'c1'), isEmpty);
    }, variant: ios);

    testWidgets('ofis albümdeki tek bir fotoğrafın okundan ifade bırakır; ok '
        'fotoğrafın köşesinde, koyu zeminde', (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _officeUid, onMac: true);

      final TestGesture mouse = await hoverOver(tester, thumbnailOf('p1'));
      expect(menuArrow, findsOneWidget);
      final Finder tileArrow = arrowAround(thumbnailOf('p1'));
      expect(tester.getRect(menuArrow).topRight,
          tester.getRect(tileArrow).topRight);
      expect(tester.widget<MessageMenuArrow>(tileArrow).iconColor,
          Colors.white);

      await macClick(tester, mouse, menuArrow);
      expect(popupLabels(tester), <String>[
        'Yanıtla',
        kMessageReactLabel,
        "Öğün Fotoğrafları'nda göster",
      ]);
      await tester.tap(popupItem(kMessageReactLabel));
      await settle(tester);
      await pickEmoji(tester, '👍');

      expect(await reactionsOf(tester, db, 'p1'),
          <String, String>{_officeUid: '👍'});
      for (final String id in _albumIds.where((id) => id != 'p1')) {
        expect(await reactionsOf(tester, db, id), isEmpty, reason: id);
      }
    }, variant: ios);

    testWidgets('öğün etiketiyle başlayan baloncukta ok baloncuk renginde; '
        'fotoğrafla başlayan eski mesajda koyu zeminde', (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _officeUid, onMac: true);
      final MessageMenuArrow mealArrow = tester.widget<MessageMenuArrow>(
          arrowAround(thumbnailOf(_singlePhotoId)));
      expect(mealArrow.background, ChatBubbleStyle.other.background);
      expect(mealArrow.iconColor, ChatBubbleStyle.other.secondaryText);

      await tester.runAsync(() => _addMessage(db, 'g1',
          minute: 40, senderId: _clientUid, photo: true));
      await settle(tester);

      final Finder legacyArrow = arrowAround(thumbnailOf('g1'));
      expect(tester.widget<MessageMenuArrow>(legacyArrow).iconColor,
          Colors.white);
      await hoverOver(tester, thumbnailOf('g1'));
      expect(tester.getRect(menuArrow).topRight,
          tester.getRect(legacyArrow).topRight);
    }, variant: ios);

    testWidgets('danışan kendi öğün fotoğrafının okundan "Fotoğrafı Sil"i '
        'seçince onay sorulur; vazgeçerse silinmez, onaylarsa silinir',
        (tester) async {
      final _RecordingMealManager meals = _RecordingMealManager();
      await pumpChat(tester,
          viewerUid: _clientUid, onMac: true, mealManager: meals);
      final String deleteLabel = MessageAction.deletePhoto.label;

      final TestGesture mouse =
          await hoverOver(tester, thumbnailOf(_singlePhotoId));
      await macClick(tester, mouse, menuArrow);
      expect(popupLabels(tester), <String>['Yanıtla', deleteLabel]);

      await tester.tap(popupItem(deleteLabel));
      await settle(tester);
      expect(anyPopupItem, findsNothing);
      expect(find.byType(FullScreenImagePage), findsNothing);
      expect(find.widgetWithText(AlertDialog, deleteLabel), findsOneWidget);
      await tester.tap(find.text('Vazgeç'));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(meals.deleted, isEmpty);

      await macClick(tester, mouse, menuArrow);
      await tester.tap(popupItem(deleteLabel));
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Sil').last);
      await settle(tester);
      expect(meals.deleted, <String>['https://x/$_singlePhotoId.jpg']);
      expect(find.text('Fotoğraf silindi.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: ios);

    testWidgets('fotoğrafın okuna tıklamak fotoğrafı açmaz; menü Esc ile '
        'kapanır, ok fare üstündeyken kalır; fotoğrafa tıklamak açar',
        (tester) async {
      await pumpChat(tester, viewerUid: _officeUid, onMac: true);
      final TestGesture mouse = await hoverOver(tester, thumbnailOf('p1'));

      await macClick(tester, mouse, menuArrow);
      expect(anyPopupItem, findsWidgets);
      expect(find.byType(FullScreenImagePage), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(anyPopupItem, findsNothing);
      expect(find.byType(FullScreenImagePage), findsNothing);
      expect(menuArrow, findsOneWidget);
      expect(tester.getRect(menuArrow).topRight,
          tester.getRect(arrowAround(thumbnailOf('p1'))).topRight);

      await macClick(tester, mouse, thumbnailOf('p1'));
      expect(anyPopupItem, findsNothing);
      expect(find.byType(FullScreenImagePage), findsOneWidget);
    }, variant: ios);

    testWidgets('menü açıkken başka bir fotoğrafa tıklamak yalnızca menüyü '
        'kapatır', (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _officeUid, onMac: true);
      final TestGesture mouse = await hoverOver(tester, thumbnailOf('p1'));
      await macClick(tester, mouse, menuArrow);
      expect(anyPopupItem, findsWidgets);

      await macClick(tester, mouse, thumbnailOf('p3'));
      expect(anyPopupItem, findsNothing);
      expect(find.byType(FullScreenImagePage), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      for (final String id in _albumIds) {
        expect(await reactionsOf(tester, db, id), isEmpty, reason: id);
      }

      await macClick(tester, mouse, menuArrow);
      expect(anyPopupItem, findsWidgets);
      expect(tester.getRect(menuArrow).topRight,
          tester.getRect(arrowAround(thumbnailOf('p3'))).topRight);
    }, variant: ios);

    testWidgets('altta yer yoksa menü okun üstünde açılır ve ekrana sığar',
        (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _clientUid, onMac: true);
      const String latest = 'Akşam yürüyüşü de yapalım';
      await tester.runAsync(() => _addMessage(db, 'n1',
          minute: 50, senderId: _officeUid, text: latest));
      await settle(tester);

      final TestGesture mouse = await hoverOver(tester, find.text(latest));
      final Rect arrow = tester.getRect(menuArrow);
      final double screenHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      await macClick(tester, mouse, menuArrow);
      final List<Rect> items = <Rect>[
        for (final String label in popupLabels(tester))
          tester.getRect(popupItem(label)),
      ];
      final double menuHeight = items.last.bottom - items.first.top;
      expect(arrow.bottom + menuHeight, greaterThan(screenHeight - 8));
      expect(items.last.bottom, lessThanOrEqualTo(arrow.top));
      expect(items.first.top, greaterThanOrEqualTo(0));

      await tester.tap(popupItem('Yanıtla'));
      await settle(tester);
      expect(find.text(latest), findsNWidgets(2));
    }, variant: ios);

    testWidgets('menü açıkken mesaj silinirse seçim bir şey yapmaz, hata '
        'olmaz', (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _clientUid, onMac: true);
      const String doomed = 'Bu mesaj silinecek';
      await tester.runAsync(() => _addMessage(db, 'n2',
          minute: 50, senderId: _officeUid, text: doomed));
      await settle(tester);

      final TestGesture mouse = await hoverOver(tester, find.text(doomed));
      await macClick(tester, mouse, menuArrow);
      expect(anyPopupItem, findsWidgets);

      await tester.runAsync(() => db
          .collection('chats')
          .doc(_clientUid)
          .collection('messages')
          .doc('n2')
          .delete());
      await settle(tester);
      expect(find.text(doomed), findsNothing);
      expect(anyPopupItem, findsWidgets);

      await tester.tap(popupItem('Yanıtla'));
      await settle(tester);
      expect(anyPopupItem, findsNothing);
      expect(find.text(doomed), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: ios);

    testWidgets('yanıt alıntılı baloncukta ok, fotoğraflı eski mesajda da '
        'baloncuk renginde ve baloncuğun köşesinde', (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, viewerUid: _officeUid, onMac: true);
      final Map<String, dynamic> quote = <String, dynamic>{
        'messageId': 'o1',
        'senderId': _officeUid,
        'text': _officeText,
      };
      const String answer = 'Peki, deneyeceğim';
      await tester.runAsync(() async {
        await _addMessage(db, 'r1',
            minute: 41, senderId: _clientUid, text: answer, replyTo: quote);
        await _addMessage(db, 'r2',
            minute: 42, senderId: _clientUid, photo: true, replyTo: quote);
      });
      await settle(tester);

      final Finder textArrow = arrowAround(find.text(answer));
      final Finder photoArrow = arrowAround(thumbnailOf('r2'));
      for (final Finder around in <Finder>[textArrow, photoArrow]) {
        final MessageMenuArrow widget = tester.widget<MessageMenuArrow>(around);
        expect(widget.background, ChatBubbleStyle.other.background);
        expect(widget.iconColor, ChatBubbleStyle.other.secondaryText);
      }

      final TestGesture mouse = await hoverOver(tester, find.text(answer));
      expect(tester.getRect(menuArrow).topRight,
          tester.getRect(textArrow).topRight);
      await mouse.moveTo(tester.getCenter(thumbnailOf('r2')));
      await settle(tester);
      expect(tester.getRect(menuArrow).topRight,
          tester.getRect(photoArrow).topRight);
      expect(find.descendant(of: photoArrow, matching: find.text(_officeText)),
          findsOneWidget);
    }, variant: ios);
  });

  testWidgets('masaüstünde yazının ve albüm fotoğrafının okundan ifade '
      'bırakılır', (tester) async {
    final FakeFirebaseFirestore db =
        await pumpChat(tester, viewerUid: _officeUid);
    expect(menuArrow, findsNothing);

    final TestGesture mouse = await hoverOver(tester, find.text(_clientText));
    final Rect arrow = tester.getRect(menuArrow);
    expect(arrow.topRight,
        tester.getRect(arrowAround(find.text(_clientText))).topRight);
    await desktopClick(tester, mouse, menuArrow);
    expect(popupLabels(tester),
        <String>['Yanıtla', kMessageReactLabel, 'Mesajı Kopyala']);
    expectMenuBelow(tester, arrow);
    await tester.tap(popupItem(kMessageReactLabel));
    await settle(tester);
    await pickEmoji(tester, '😢');
    expect(await reactionsOf(tester, db, 'c1'),
        <String, String>{_officeUid: '😢'});

    await mouse.moveTo(tester.getCenter(thumbnailOf('p2')));
    await settle(tester);
    expect(tester.getRect(menuArrow).topRight,
        tester.getRect(arrowAround(thumbnailOf('p2'))).topRight);
    await desktopClick(tester, mouse, menuArrow);
    await tester.tap(popupItem(kMessageReactLabel));
    await settle(tester);
    await pickEmoji(tester, '🙏');
    expect(await reactionsOf(tester, db, 'p2'),
        <String, String>{_officeUid: '🙏'});
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('masaüstünde oktan "Yanıtla" yanıt şeridine alır, "Mesajı '
      'Kopyala" panoya yazar', (tester) async {
    final List<String?> clipboard = <String?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String?);
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await pumpChat(tester, viewerUid: _officeUid);
    final TestGesture mouse = await hoverOver(tester, find.text(_clientText));
    await desktopClick(tester, mouse, menuArrow);
    await tester.tap(popupItem('Mesajı Kopyala'));
    await settle(tester);
    expect(clipboard, <String?>[_clientText]);

    await desktopClick(tester, mouse, menuArrow);
    await tester.tap(popupItem('Yanıtla'));
    await settle(tester);
    expect(find.text(_clientText), findsNWidgets(2));

    await mouse.moveTo(Offset.zero);
    await settle(tester);
    expect(menuArrow, findsNothing);
    await mouse.moveTo(tester.getCenter(find.text(_officeText)));
    await settle(tester);
    expect(tester.getRect(menuArrow).topRight,
        tester.getRect(arrowAround(find.text(_officeText))).topRight);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('iPhone, iPad ve Android\'de fare gelince de ok çıkmaz',
      (tester) async {
    await pumpChat(tester, viewerUid: _officeUid);
    expect(find.byType(MessageMenuArrow), findsNothing);

    final TestGesture mouse = await hoverOver(tester, find.text(_clientText));
    expect(menuArrow, findsNothing);
    await mouse.moveTo(tester.getCenter(thumbnailOf('p1')));
    await settle(tester);
    expect(menuArrow, findsNothing);
    expect(find.byType(MessageMenuArrow), findsNothing);
  }, variant: const TargetPlatformVariant(<TargetPlatform>{
    TargetPlatform.iOS,
    TargetPlatform.android,
  }));
}
