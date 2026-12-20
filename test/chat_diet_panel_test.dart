import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ngy_app/models/diet_model.dart';
import 'package:ngy_app/models/meal_model.dart';
import 'package:ngy_app/models/special_line_model.dart';
import 'package:ngy_app/pages/chat_page_new.dart';
import 'package:ngy_app/providers/chat_manager_new.dart';
import 'package:ngy_app/providers/diet_provider.dart';
import 'package:ngy_app/providers/meal_state_and_upload_manager.dart';
import 'package:ngy_app/providers/special_lines_provider.dart';
import 'package:ngy_app/services/ios_app_on_mac.dart';
import 'package:ngy_app/services/meal_photo_loader.dart';
import 'package:ngy_app/widgets/chat/chat_diet_panel.dart';
import 'package:ngy_app/widgets/labeled_action_button.dart';
import 'package:provider/provider.dart';

import 'paged_chat_fake.dart';

const String _clientUid = 'danisan-1';
const String _officeText = 'Bugün iki litre su içmeyi unutmayın';
const String _decemberDiet = 'Aralık diyeti';
const String _januaryDiet = 'Ocak diyeti';
const String _decemberLunch = 'Izgara tavuk, bol yeşillikli salata';
const String _januaryLunch = 'Fırında somon, bulgur pilavı';
const String _breakfast = 'Haşlanmış yumurta, beyaz peynir';

final String _officeUid = ChatManager.chatOfficeIds.first;

class _FakeSpecialLines extends ChangeNotifier
    implements SpecialLinesProvider {
  _FakeSpecialLines({this.fails = false});

  final bool fails;
  int fetches = 0;

  @override
  bool hasLoaded = false;

  @override
  Future<List<SpecialLineConfig>> fetchSpecialLines({
    bool force = false,
  }) async {
    fetches++;
    if (fails) throw StateError('çevrimdışı');
    hasLoaded = true;
    return const <SpecialLineConfig>[];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

CollectionReference<Map<String, dynamic>> _dietsOf(
  FirebaseFirestore db,
) =>
    db.collection('users').doc(_clientUid).collection('dietLists');

Future<void> _addDiet(
  FirebaseFirestore db,
  String id, {
  required String name,
  required DateTime uploadTime,
  required String lunch,
}) {
  return _dietsOf(db).doc(id).set(<String, dynamic>{
    'userId': _clientUid,
    'displayName': name,
    'uploadTime': Timestamp.fromDate(uploadTime),
    'createDate': Timestamp.fromDate(uploadTime),
    'subtitles': <String, dynamic>{
      Meals.br.name: <String, dynamic>{
        'time': '08:30',
        'content': <Map<String, dynamic>>[
          <String, dynamic>{'content': _breakfast},
        ],
      },
      Meals.lunch.name: <String, dynamic>{
        'time': '12:30',
        'content': <Map<String, dynamic>>[
          <String, dynamic>{'content': lunch},
        ],
      },
    },
  });
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  group('DietProvider son diyet', () {
    test('en son yüklenen diyeti canlı izler ve aklında tutar', () async {
      final FakeFirebaseFirestore db = FakeFirebaseFirestore();
      await _addDiet(db, 'd1',
          name: _decemberDiet,
          uploadTime: DateTime(2026, 12, 1),
          lunch: _decemberLunch);
      final DietProvider diets = DietProvider(db: db);

      expect(diets.hasLatestDiet(_clientUid), isFalse);
      final List<DietDocument?> seen = <DietDocument?>[];
      final Stream<DietDocument?> stream = diets.watchLatestDiet(_clientUid);
      final subscription = stream.listen(seen.add);
      await pumpEventQueue();

      expect(seen.map((DietDocument? d) => d?.displayName),
          <String?>[_decemberDiet]);
      expect(diets.hasLatestDiet(_clientUid), isTrue);
      expect(diets.latestDietOf(_clientUid)?.docId, 'd1');

      await _addDiet(db, 'd2',
          name: _januaryDiet,
          uploadTime: DateTime(2026, 12, 18),
          lunch: _januaryLunch);
      await pumpEventQueue();

      expect(seen.last?.displayName, _januaryDiet);
      expect(diets.latestDietOf(_clientUid)?.docId, 'd2');

      await _dietsOf(db).doc('d2').delete();
      await _dietsOf(db).doc('d1').delete();
      await pumpEventQueue();

      expect(seen.last, isNull);
      expect(diets.hasLatestDiet(_clientUid), isTrue);
      expect(diets.latestDietOf(_clientUid), isNull);
      await subscription.cancel();
    });

    test('diyet eklenince, düzenlenince ya da silinince eskisi unutulur',
        () async {
      final FakeFirebaseFirestore db = FakeFirebaseFirestore();
      await _addDiet(db, 'd1',
          name: _decemberDiet,
          uploadTime: DateTime(2020, 12, 1),
          lunch: _decemberLunch);
      final DietProvider diets = DietProvider(db: db);

      Future<void> remember() async {
        await diets.watchLatestDiet(_clientUid).first;
        expect(diets.hasLatestDiet(_clientUid), isTrue);
      }

      await remember();
      final String created = await diets.createDiet(
        userId: _clientUid,
        dietData: <String, dynamic>{
          'displayName': _januaryDiet,
          'subtitles': <String, dynamic>{},
        },
      );
      expect(diets.hasLatestDiet(_clientUid), isFalse);

      await remember();
      expect(diets.latestDietOf(_clientUid)?.docId, created);
      await diets.updateDiet(
        userId: _clientUid,
        docId: created,
        subtitles: <String, dynamic>{},
        displayName: 'Ocak diyeti (düzeltildi)',
      );
      expect(diets.hasLatestDiet(_clientUid), isFalse);

      await remember();
      await diets.deleteDiet(userId: _clientUid, docId: created);
      expect(diets.hasLatestDiet(_clientUid), isFalse);

      expect((await diets.watchLatestDiet(_clientUid).first)?.docId, 'd1');
      expect((await diets.fetchLatestDietDocument(_clientUid))?.docId, 'd1');
    });
  });

  group('Sohbette Diyet düğmesi', () {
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
      required Size size,
      bool office = true,
      bool withDiets = true,
      _FakeSpecialLines? specialLines,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await setIosAppOnMac(false);

      MealPhotoLoader.instance
        ..client = MockClient((request) async => http.Response('', 404))
        ..cacheDirectory = null;

      final FakeFirebaseFirestore db = FakeFirebaseFirestore();
      await tester.runAsync(() async {
        await db
            .collection('chats')
            .doc(_clientUid)
            .collection('messages')
            .doc('o1')
            .set(<String, dynamic>{
          'chatId': _clientUid,
          'senderId': _officeUid,
          'text': _officeText,
          'createdAt': Timestamp.now(),
          'clientCreatedAt': Timestamp.now(),
        });
        if (withDiets) {
          await _addDiet(db, 'd1',
              name: _decemberDiet,
              uploadTime: DateTime(2026, 12, 1, 9, 15),
              lunch: _decemberLunch);
        }
      });
      final PagedFakeChat chat = PagedFakeChat(db,
          currentUid: office ? _officeUid : _clientUid);
      addTearDown(chat.dispose);

      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<ChatManager>.value(value: chat),
          ChangeNotifierProvider<MealManager>(create: (_) => MealManager()),
          ChangeNotifierProvider<DietProvider>(
              create: (_) => DietProvider(db: db)),
          ChangeNotifierProvider<SpecialLinesProvider>.value(
              value: specialLines ?? _FakeSpecialLines()),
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

    final Finder dietButton =
        find.widgetWithText(LabeledActionButton, 'Diyet');
    final Finder panel = find.byType(ChatDietPanel);
    final Finder sheetPanel = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(ChatDietPanel),
    );

    Future<void> tapDiet(WidgetTester tester) async {
      await tester.tap(dietButton);
      await settle(tester);
    }

    testWidgets('danışan kendi sohbetinde Diyet düğmesini görmez',
        (tester) async {
      await pumpChat(tester, size: const Size(1200, 900), office: false);

      expect(find.text(_officeText), findsOneWidget);
      expect(dietButton, findsNothing);
      expect(panel, findsNothing);
    });

    testWidgets(
        'geniş ekranda diyet sohbetin yanında açılır, sohbet görünür kalır',
        (tester) async {
      final _FakeSpecialLines specialLines = _FakeSpecialLines();
      await pumpChat(tester,
          size: const Size(1200, 900), specialLines: specialLines);

      expect(dietButton, findsOneWidget);
      expect(find.byTooltip('Diyeti göster'), findsOneWidget);
      expect(panel, findsNothing);

      await tapDiet(tester);

      expect(panel, findsOneWidget);
      expect(sheetPanel, findsNothing);
      expect(find.byTooltip('Diyeti gizle'), findsOneWidget);
      expect(find.text(_decemberDiet), findsOneWidget);
      expect(find.text('Yüklenme: 01 Aralık 2026, 09:15'), findsOneWidget);
      expect(find.text(_officeText), findsOneWidget);
      expect(specialLines.fetches, 1);

      final Rect panelRect = tester.getRect(panel);
      expect(panelRect.right, 1200);
      expect(panelRect.width, closeTo(432, 0.01));
      expect(tester.getRect(find.text(_officeText)).right,
          lessThan(panelRect.left));

      await tester.tap(find.text(Meals.lunch.displayLabel));
      await settle(tester);
      expect(find.text(_decemberLunch), findsOneWidget);

      await tapDiet(tester);
      expect(panel, findsNothing);
      expect(find.byTooltip('Diyeti göster'), findsOneWidget);

      await tapDiet(tester);
      expect(panel, findsOneWidget);
      await tester.tap(find.byTooltip(ChatDietPanel.closeTooltip));
      await settle(tester);
      expect(panel, findsNothing);
      expect(specialLines.fetches, 1);
    });

    testWidgets('yeniden açınca diyet beklemeden görünür, yenisi canlı gelir',
        (tester) async {
      final FakeFirebaseFirestore db =
          await pumpChat(tester, size: const Size(1200, 900));

      await tapDiet(tester);
      await tester.tap(find.text(Meals.lunch.displayLabel));
      await settle(tester);
      expect(find.text(_decemberLunch), findsOneWidget);
      await tapDiet(tester);
      expect(panel, findsNothing);

      await tester.tap(dietButton);
      await tester.pump();
      expect(find.text(_decemberDiet), findsOneWidget);
      expect(find.text(ChatDietPanel.loadingText), findsNothing);
      expect(find.text(Meals.lunch.displayLabel), findsOneWidget);
      expect(find.text(_decemberLunch), findsNothing);
      await settle(tester);

      await tester.tap(find.text(Meals.lunch.displayLabel));
      await settle(tester);
      expect(find.text(_decemberLunch), findsOneWidget);

      await tester.runAsync(() => _addDiet(db, 'd2',
          name: _januaryDiet,
          uploadTime: DateTime(2026, 12, 18, 14, 5),
          lunch: _januaryLunch));
      await settle(tester);

      expect(find.text(_januaryDiet), findsOneWidget);
      expect(find.text(_decemberDiet), findsNothing);
      expect(find.text('Yüklenme: 18 Aralık 2026, 14:05'), findsOneWidget);
      expect(find.text(_decemberLunch), findsNothing);
      expect(find.text(_januaryLunch), findsNothing);
      await tester.tap(find.text(Meals.lunch.displayLabel));
      await settle(tester);
      expect(find.text(_januaryLunch), findsOneWidget);
    });

    testWidgets('özel satırlar okunamasa da diyet gösterilir',
        (tester) async {
      final _FakeSpecialLines specialLines = _FakeSpecialLines(fails: true);
      await pumpChat(tester,
          size: const Size(1200, 900), specialLines: specialLines);

      await tapDiet(tester);

      expect(specialLines.fetches, 1);
      expect(find.text(_decemberDiet), findsOneWidget);
      expect(find.text(ChatDietPanel.loadingText), findsNothing);
      expect(find.text(Meals.lunch.displayLabel), findsOneWidget);
    });

    testWidgets('pencere daralınca yan panel çekilir, genişleyince geri gelir',
        (tester) async {
      await pumpChat(tester, size: const Size(1200, 900));
      await tapDiet(tester);
      expect(panel, findsOneWidget);

      tester.view.physicalSize = const Size(800, 900);
      await settle(tester);
      expect(panel, findsNothing);
      expect(find.text(_officeText), findsOneWidget);

      tester.view.physicalSize = const Size(1200, 900);
      await settle(tester);
      expect(panel, findsOneWidget);
    });

    testWidgets('telefonda diyet alttan açılan pencerede görünür',
        (tester) async {
      await pumpChat(tester, size: const Size(400, 800));

      expect(dietButton, findsOneWidget);
      await tapDiet(tester);

      expect(sheetPanel, findsOneWidget);
      expect(find.text(_decemberDiet), findsOneWidget);
      expect(tester.getSize(sheetPanel).height, closeTo(800 * 0.9, 1));

      await tester.tap(find.text(Meals.br.displayLabel));
      await settle(tester);
      expect(find.text(_breakfast), findsOneWidget);

      await tester.tap(find.byTooltip(ChatDietPanel.closeTooltip));
      await settle(tester);
      expect(panel, findsNothing);
      expect(find.text(_officeText), findsOneWidget);
    });

    testWidgets('diyeti olmayan danışanda boş durum yazısı görünür',
        (tester) async {
      await pumpChat(tester, size: const Size(1200, 900), withDiets: false);

      await tapDiet(tester);

      expect(panel, findsOneWidget);
      expect(find.text(ChatDietPanel.emptyText), findsOneWidget);
    });
  });
}
