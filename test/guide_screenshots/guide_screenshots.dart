import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:ngy_app/models/admin_notification.dart';
import 'package:ngy_app/models/blood_test_note.dart';
import 'package:ngy_app/models/feature_test_checklist.dart';
import 'package:ngy_app/models/feature_test_plan.dart';
import 'package:ngy_app/models/meal_model.dart';
import 'package:ngy_app/models/special_line_model.dart';
import 'package:ngy_app/models/test_attachment.dart';
import 'package:ngy_app/models/user_model.dart';
import 'package:ngy_app/pages/admin_notifications_page.dart';
import 'package:ngy_app/pages/chat_page_new.dart';
import 'package:ngy_app/pages/document_control_page.dart';
import 'package:ngy_app/pages/feature_test_tools.dart';
import 'package:ngy_app/providers/admin_notifications_provider.dart';
import 'package:ngy_app/providers/appointment_colors_provider.dart';
import 'package:ngy_app/providers/blood_test_provider.dart';
import 'package:ngy_app/providers/chat_manager_new.dart';
import 'package:ngy_app/providers/diet_provider.dart';
import 'package:ngy_app/providers/meal_photo_notifications_provider.dart';
import 'package:ngy_app/providers/meal_state_and_upload_manager.dart';
import 'package:ngy_app/providers/special_lines_provider.dart';
import 'package:ngy_app/providers/test_provider.dart';
import 'package:ngy_app/providers/user_provider.dart';
import 'package:ngy_app/services/admin_notification_delivery.dart';
import 'package:ngy_app/services/ios_app_on_mac.dart';
import 'package:ngy_app/services/meal_photo_loader.dart';
import 'package:ngy_app/tabs/tests_tab.dart';
import 'package:ngy_app/utils/calendar_day.dart';
import 'package:ngy_app/widgets/blood_test_note_view.dart';
import 'package:ngy_app/widgets/blood_test_status_card.dart';
import 'package:ngy_app/widgets/chat/chat_diet_panel.dart';
import 'package:ngy_app/widgets/labeled_action_button.dart';
import 'package:ngy_app/widgets/meal_thumbnail_image.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../paged_chat_fake.dart';

const String _admin = 'admin-1';
const String _ayse = 'Ayşe Yılmaz';
const String _mehmet = 'Mehmet Demir';
const String _elif = 'Elif Şahin';
const String _selin = 'Selin Koç';

final String _outDir = Platform.environment['GUIDE_SHOTS_DIR'] ??
    'build/guide_screenshots';
final String _officeUid = ChatManager.chatOfficeIds.first;
final DateTime _today = DateUtils.dateOnly(DateTime.now());
final GlobalKey _frame = GlobalKey();

DateTime _day(int offset) =>
    DateTime(_today.year, _today.month, _today.day + offset);

final ThemeData _appTheme = ThemeData(
  primarySwatch: Colors.purple,
  primaryColor: const Color(0xFFA16AEC),
  scaffoldBackgroundColor: Colors.grey[100],
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xFFA16AEC),
    titleTextStyle: TextStyle(
      fontFamily: 'Roboto',
      color: Colors.white,
      fontSize: 20,
      fontWeight: FontWeight.bold,
    ),
    iconTheme: IconThemeData(color: Colors.white),
    elevation: 2,
  ),
  textTheme: const TextTheme(bodyMedium: TextStyle(color: Colors.black87)),
  cardColor: Colors.white,
  iconTheme: const IconThemeData(color: Color(0xFFA16AEC)),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: const Color(0xFFA16AEC),
      foregroundColor: Colors.white,
    ),
  ),
);

const Map<int, String> _locativeSuffix = {
  1: 'ta', 2: 'ta', 3: 'ta', 4: 'da', 5: 'ta', 6: 'da',
  7: 'da', 8: 'ta', 9: 'de', 10: 'de', 11: 'da', 12: 'ta',
};
const Map<int, String> _dativeSuffix = {
  1: 'a', 2: 'a', 3: 'a', 4: 'a', 5: 'a', 6: 'a',
  7: 'a', 8: 'a', 9: 'e', 10: 'e', 11: 'a', 12: 'a',
};

String _dayMonth(DateTime date) => DateFormat('d MMMM', 'tr_TR').format(date);

String _onDay(DateTime date) =>
    "${_dayMonth(date)}'${_locativeSuffix[date.month]}";

String _toDay(DateTime date) =>
    "${_dayMonth(date)}'${_dativeSuffix[date.month]}";

class _Customer {
  const _Customer(
    this.id,
    this.name,
    this.surname, {
    required this.createdDaysAgo,
    this.testDaysAgo,
  });

  final String id;
  final String name;
  final String surname;
  final int createdDaysAgo;
  final int? testDaysAgo;
}

const List<_Customer> _customers = [
  _Customer('ayse', 'Ayşe', 'Yılmaz', createdDaysAgo: 400, testDaysAgo: 104),
  _Customer('mehmet', 'Mehmet', 'Demir',
      createdDaysAgo: 500, testDaysAgo: 131),
  _Customer('elif', 'Elif', 'Şahin', createdDaysAgo: 24),
  _Customer('zeynep', 'Zeynep', 'Kaya', createdDaysAgo: 300, testDaysAgo: 85),
  _Customer('can', 'Can', 'Öztürk', createdDaysAgo: 200, testDaysAgo: 47),
  _Customer('selin', 'Selin', 'Koç', createdDaysAgo: 90, testDaysAgo: 18),
];

class _NoScheduler implements AdminNotificationScheduler {
  @override
  bool get isSupported => false;

  @override
  Future<bool> showNow({
    required String docId,
    required String title,
    required String body,
    String? notificationKey,
  }) async =>
      true;

  @override
  Future<bool> schedule({
    required String docId,
    required String title,
    required String body,
    required DateTime fireAt,
  }) async =>
      false;

  @override
  Future<void> cancel(String docId) async {}

  @override
  Future<Set<String>> pendingDocIds() async => const {};
}

class _FakeSpecialLines extends ChangeNotifier
    implements SpecialLinesProvider {
  @override
  bool hasLoaded = false;

  @override
  Future<List<SpecialLineConfig>> fetchSpecialLines({
    bool force = false,
  }) async {
    hasLoaded = true;
    return const <SpecialLineConfig>[];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _Env {
  _Env() {
    notifications = AdminNotificationsProvider(
      db: db,
      currentUid: () => _admin,
      delivery: AdminNotificationDelivery(
        local: _NoScheduler(),
        banner: ({required title, required body, required data}) {},
        osShowsInForeground: false,
      ),
    );
  }

  final FakeFirebaseFirestore db = FakeFirebaseFirestore();
  late final AdminNotificationsProvider notifications;

  List<SingleChildWidget> get providers => [
        ChangeNotifierProvider<AdminNotificationsProvider>.value(
            value: notifications),
        ChangeNotifierProvider(
          create: (_) => BloodTestProvider(
            notifications: notifications,
            db: db,
            currentUid: () => _admin,
          ),
        ),
        ChangeNotifierProvider(create: (_) => TestProvider(db: db)),
        ChangeNotifierProvider(create: (_) => UserProvider()),
        ChangeNotifierProvider(
            create: (_) => MealPhotoNotificationsProvider(db: db)),
        ChangeNotifierProvider(
            create: (_) => AppointmentColorsProvider(db: db)),
      ];

  Future<void> addCustomer(_Customer customer) async {
    final DocumentReference<Map<String, dynamic>> user =
        db.collection('users').doc(customer.id);
    await user.set({
      'name': customer.name,
      'surname': customer.surname,
      'email': '${customer.id}@ornek.com',
      'role': 'customer',
      'createDate': Timestamp.fromDate(
          DateTime.now().subtract(Duration(days: customer.createdDaysAgo))),
      UserModel.bloodTestPresentField: customer.testDaysAgo != null,
    });
    await user.collection('subscriptions').add({'status': 'active'});
    final int? testDaysAgo = customer.testDaysAgo;
    if (testDaysAgo != null) {
      await user.collection('tests').add({
        TestAttachment.fileNameField: 'kan_tahlili.pdf',
        TestAttachment.uploadTimeField: Timestamp.fromDate(_day(1 - testDaysAgo)
            .add(const Duration(hours: 14, minutes: 20))),
        TestAttachment.isBloodTestField: true,
        TestAttachment.bloodTestDateField:
            calendarDayToTimestamp(_day(-testDaysAgo)),
        TestAttachment.bloodTestReminderField: true,
      });
    }
  }

  Future<void> addCustomers() async {
    for (final _Customer customer in _customers) {
      await addCustomer(customer);
    }
  }

  Future<void> addNote(String userId, String text, {DateTime? waitUntil}) =>
      db.collection(BloodTestNote.collection).doc(userId).set({
        BloodTestNote.textField: text,
        BloodTestNote.waitUntilField:
            waitUntil == null ? null : calendarDayToTimestamp(waitUntil),
        BloodTestNote.updatedAtField: Timestamp.fromDate(
            DateTime.now().subtract(const Duration(hours: 3))),
        BloodTestNote.updatedByField: _admin,
      });

  Future<void> addVariedNotes() async {
    await addNote('ayse',
        'Hatırlatma yapıldı. ${_onDay(_day(10))} kan tahlili yaptıracak.',
        waitUntil: _day(10));
    await addNote('mehmet',
        "Tahlil için ${_toDay(_day(-4))} kadar süre istemişti, henüz "
        'yüklemedi. Tekrar aranacak.',
        waitUntil: _day(-4));
    await addNote(
        'selin',
        'Bazı parametreler eksik (B12, D vitamini, ferritin). Eksikleri '
            'yaptırıp gönderecek.');
  }
}

Widget _guideApp(List<SingleChildWidget> providers, Widget home) {
  return MultiProvider(
    providers: providers,
    child: RepaintBoundary(
      key: _frame,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _appTheme,
        supportedLocales: const [Locale('tr', 'TR'), Locale('en', 'US')],
        locale: const Locale('tr', 'TR'),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: home,
      ),
    ),
  );
}

void _useScreen(WidgetTester tester, Size size, {double ratio = 2}) {
  tester.view.devicePixelRatio = ratio;
  tester.view.physicalSize = size * ratio;
  addTearDown(tester.view.reset);
}

List<double> _rectJson(Rect rect) =>
    [rect.left, rect.top, rect.right, rect.bottom];

Rect _markRect(WidgetTester tester, Object target) =>
    target is Rect ? target : tester.getRect(target as Finder);

Rect _textRect(WidgetTester tester, Finder finder) {
  final Rect box = tester.getRect(finder);
  final double width = math.min(
      tester
          .renderObject<RenderParagraph>(finder)
          .getMaxIntrinsicWidth(double.infinity),
      box.width);
  return Rect.fromLTWH(box.left, box.top, width, box.height);
}

Future<void> _shot(
  WidgetTester tester,
  String name, {
  Map<String, Object> marks = const {},
  Finder? focus,
}) async {
  await tester.pump(const Duration(milliseconds: 300));
  final RenderRepaintBoundary boundary =
      _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final double ratio = tester.view.devicePixelRatio;
  final Size size = tester.view.physicalSize / ratio;
  final Map<String, Object> meta = {
    'today': DateFormat('yyyy-MM-dd').format(_today),
    'ratio': ratio,
    'width': size.width,
    'height': size.height,
    'marks': {
      for (final MapEntry<String, Object> mark in marks.entries)
        mark.key: _rectJson(_markRect(tester, mark.value)),
    },
    if (focus != null) 'focus': _rectJson(tester.getRect(focus)),
  };
  await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage(pixelRatio: ratio);
    final ByteData? png =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final Directory dir = Directory(_outDir)..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    File('${dir.path}/$name.json').writeAsStringSync(jsonEncode(meta));
  });
}

void _guideTest(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (WidgetTester tester) async {
    debugDisableShadows = false;
    try {
      await body(tester);
    } finally {
      debugDisableShadows = true;
    }
  });
}

Future<void> _loadFonts() async {
  final String root = Platform.environment['FLUTTER_ROOT'] ?? '/root/flutter';
  final String dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String file) async =>
      ByteData.sublistView(await File('$dir/$file').readAsBytes());
  final FontLoader roboto = FontLoader('Roboto');
  for (final String file in const [
    'Roboto-Regular.ttf',
    'Roboto-Italic.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Black.ttf',
    'Roboto-Light.ttf',
  ]) {
    roboto.addFont(read(file));
  }
  await roboto.load();
  final FontLoader icons = FontLoader('MaterialIcons')
    ..addFont(read('MaterialIcons-Regular.otf'));
  await icons.load();
}

Finder _rowOf(String name) => find.ancestor(
      of: find.text(name),
      matching: find.byWidgetPredicate(
          (Widget widget) => widget.runtimeType.toString() == '_StatusRow'),
    );

Finder _inRow(String name, Finder matching) =>
    find.descendant(of: _rowOf(name), matching: matching).first;

Finder _addNoteOf(String name) =>
    _inRow(name, find.byType(LabeledActionButton));

Finder _noteOf(String name) => _inRow(name, find.byType(BloodTestNoteView));

final Finder _dialog = find.byType(AlertDialog);

final Finder _dialogBox = find
    .descendant(of: _dialog.first, matching: find.byType(Material))
    .first;

Finder _inDialog(Finder matching) =>
    find.descendant(of: _dialog.first, matching: matching).first;

final Finder _saveButton = find.widgetWithText(FilledButton, 'Kaydet');

Finder _dateTile() => find.ancestor(
      of: find.text('Danışanın verdiği tarih (isteğe bağlı)'),
      matching: find.byType(ListTile),
    );

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

Future<void> _check(WidgetTester tester) async {
  await tester.tap(find.text('Kan tahlillerini kontrol et'));
  await _settle(tester);
}

Future<void> _typePickerDate(WidgetTester tester, DateTime date) async {
  final Finder picker = find.byType(DatePickerDialog);
  final String typed = MaterialLocalizations.of(tester.element(picker))
      .formatCompactDate(date);
  await tester.enterText(
      find.descendant(of: picker, matching: find.byType(TextField)), typed);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

Future<void> _confirmPicker(WidgetTester tester) async {
  await tester.tap(find.descendant(
      of: find.byType(DatePickerDialog), matching: find.text('Tamam')));
  await tester.pumpAndSettle();
}

Future<void> _setNoteTime(WidgetTester tester, _Env env, String userId,
    int hour, int minute) async {
  await env.db.collection(BloodTestNote.collection).doc(userId).update({
    BloodTestNote.updatedAtField: Timestamp.fromDate(
        DateTime(_today.year, _today.month, _today.day, hour, minute)),
  });
  await tester
      .element(find.byType(DocumentControlPage))
      .read<BloodTestProvider>()
      .fetchNotes();
  await tester.pumpAndSettle();
}

Future<void> _closeInfo(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(TextButton, 'Tamam').last);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  await tester.pump();
  await tester.tap(_saveButton);
  await _settle(tester);
}

Future<Uint8List> _lunchPhoto() async {
  const double width = 1200;
  const double height = 900;
  final math.Random random = math.Random(7);
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, width, height),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(width, height),
        const [Color(0xFFA1887F), Color(0xFF6D4C41)],
      ),
  );
  for (int i = 0; i < 30; i++) {
    final double y = i * 31.0 + random.nextDouble() * 8;
    canvas.drawLine(
      Offset(0, y),
      Offset(width, y + random.nextDouble() * 16 - 8),
      Paint()
        ..color = const Color(0x1F000000)
        ..strokeWidth = 2 + random.nextDouble() * 4,
    );
  }

  const Offset bowl = Offset(1040, 170);
  canvas.drawCircle(bowl + const Offset(8, 14), 120,
      Paint()
        ..color = const Color(0x55000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18));
  canvas.drawCircle(bowl, 120, Paint()..color = const Color(0xFF90A4AE));
  canvas.drawCircle(bowl, 100, Paint()..color = const Color(0xFFFFFDF5));
  canvas.drawCircle(bowl + const Offset(-26, -22), 30,
      Paint()..color = const Color(0x22FFFFFF));

  const Offset plate = Offset(540, 470);
  canvas.drawCircle(plate + const Offset(16, 24), 380,
      Paint()
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28));
  canvas.drawCircle(plate, 380, Paint()..color = const Color(0xFFF4F4F4));
  canvas.drawCircle(plate, 300, Paint()..color = Colors.white);
  canvas.drawCircle(
      plate,
      300,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = const Color(0xFFE6E6E6));

  const List<Color> greens = [
    Color(0xFF7CB342),
    Color(0xFF558B2F),
    Color(0xFF9CCC65),
    Color(0xFF689F38),
    Color(0xFF33691E),
  ];
  for (int i = 0; i < 95; i++) {
    final double angle = random.nextDouble() * math.pi * 2;
    final double radius = math.sqrt(random.nextDouble()) * 165;
    final Offset at = plate +
        Offset(-120 + math.cos(angle) * radius,
            -10 + math.sin(angle) * radius);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(random.nextDouble() * math.pi);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: 64 + random.nextDouble() * 46,
        height: 26 + random.nextDouble() * 20,
      ),
      Paint()..color = greens[random.nextInt(greens.length)],
    );
    canvas.restore();
  }
  for (int i = 0; i < 9; i++) {
    final double angle = random.nextDouble() * math.pi * 2;
    final double radius = random.nextDouble() * 140;
    final Offset at = plate +
        Offset(-120 + math.cos(angle) * radius,
            -10 + math.sin(angle) * radius);
    canvas.drawCircle(at, 34, Paint()..color = const Color(0xFFC5E1A5));
    canvas.drawCircle(
        at,
        34,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..color = const Color(0xFF33691E));
  }
  for (int i = 0; i < 8; i++) {
    final double angle = random.nextDouble() * math.pi * 2;
    final double radius = 40 + random.nextDouble() * 120;
    final Offset at = plate +
        Offset(-120 + math.cos(angle) * radius,
            -10 + math.sin(angle) * radius);
    canvas.drawCircle(at, 27, Paint()..color = const Color(0xFFE53935));
    canvas.drawCircle(at + const Offset(-8, -9), 8,
        Paint()..color = const Color(0x88FFFFFF));
  }
  for (int i = 0; i < 5; i++) {
    canvas.save();
    canvas.translate(plate.dx + 170 + i * 6, plate.dy - 170 + i * 66);
    canvas.rotate(-0.42);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          const Rect.fromLTWH(-95, -27, 190, 54), const Radius.circular(24)),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, -27),
          const Offset(0, 27),
          const [Color(0xFFEAC07A), Color(0xFFB8732C)],
        ),
    );
    for (int k = -2; k <= 2; k++) {
      canvas.drawLine(
        Offset(k * 32.0 - 9, -24),
        Offset(k * 32.0 + 9, 24),
        Paint()
          ..color = const Color(0xAA5D3A16)
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();
  }

  canvas.save();
  canvas.translate(1010, 700);
  canvas.rotate(0.2);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
        const Rect.fromLTWH(-110, -90, 220, 180), const Radius.circular(46)),
    Paint()..color = const Color(0xFF8D5524),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
        const Rect.fromLTWH(-94, -74, 188, 148), const Radius.circular(38)),
    Paint()..color = const Color(0xFFD7B47E),
  );
  for (int i = 0; i < 40; i++) {
    canvas.drawCircle(
      Offset(-80 + random.nextDouble() * 160, -60 + random.nextDouble() * 120),
      2.5,
      Paint()..color = const Color(0xFF8D6E63),
    );
  }
  canvas.restore();

  final ui.Image image = await recorder
      .endRecording()
      .toImage(width.toInt(), height.toInt());
  final ByteData? bytes =
      await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

Map<String, dynamic> _meal(String time, List<String> lines) => {
      'time': time,
      'content': [
        for (final String line in lines) {'content': line},
      ],
    };

Future<void> _addDiet(FirebaseFirestore db, String userId) =>
    db.collection('users').doc(userId).collection('dietLists').doc('d1').set({
      'userId': userId,
      'displayName': 'Ayşe Yılmaz - Aralık Diyeti',
      'uploadTime': Timestamp.fromDate(
          DateTime(_today.year, _today.month, _today.day - 17, 14, 20)),
      'createDate': Timestamp.fromDate(
          DateTime(_today.year, _today.month, _today.day - 17, 14, 20)),
      'waterGoal': 'Su Hedefi: Günde 2,5 litre',
      'sportGoal': 'Spor Hedefi: Haftada 3 gün 45 dakika tempolu yürüyüş',
      'subtitles': {
        Meals.br.name: _meal('08:00', const [
          '1 adet haşlanmış yumurta',
          '2 dilim (30 g) beyaz peynir',
          'Bol yeşillik, 5-6 zeytin',
          '1 dilim tam buğday ekmeği',
        ]),
        Meals.firstmid.name: _meal('10:30', const [
          '1 orta boy elma',
          '10 adet çiğ badem',
        ]),
        Meals.lunch.name: _meal('12:30', const [
          '150 g ızgara tavuk göğsü',
          'Bol yeşillikli salata (1 tatlı kaşığı zeytinyağı)',
          '1 dilim tam buğday ekmeği',
          '1 kase yoğurt',
        ]),
        Meals.secondmid.name: _meal('16:00', const [
          '1 su bardağı ayran',
          '2 adet tam buğday galeta',
        ]),
        Meals.dinner.name: _meal('19:00', const [
          '1 porsiyon zeytinyağlı sebze yemeği',
          '4 yemek kaşığı bulgur pilavı',
          '1 kase cacık',
        ]),
        Meals.thirdmid.name: _meal('21:30', const [
          '1 su bardağı süt',
          '1 adet kuru incir',
        ]),
      },
    });

Future<void> _addMessage(
  FirebaseFirestore db,
  String chatId,
  String id, {
  required int hour,
  required int minute,
  required String sender,
  required String text,
  bool photo = false,
  int daysAgo = 0,
}) {
  final Timestamp at = Timestamp.fromDate(DateTime(
      _today.year, _today.month, _today.day - daysAgo, hour, minute));
  return db
      .collection('chats')
      .doc(chatId)
      .collection('messages')
      .doc(id)
      .set({
    'chatId': chatId,
    'senderId': sender,
    'text': text,
    if (photo) 'imageUrl': 'https://ornek.com/$id.jpg',
    if (photo) 'thumbUrl': 'https://ornek.com/${id}_thumb.jpg',
    if (photo) 'imageWidth': 1200,
    if (photo) 'imageHeight': 900,
    'createdAt': at,
    'clientCreatedAt': at,
  });
}

Future<void> _seedChat(
    FirebaseFirestore db, String chatId, String firstName) async {
  await _addMessage(db, chatId, 'm0a',
      daysAgo: 1,
      hour: 19,
      minute: 12,
      sender: chatId,
      text: 'Akşam yemeğinde fırında somon ve sebze yaptım, porsiyonu '
          'diyetteki gibi tuttum.');
  await _addMessage(db, chatId, 'm0b',
      daysAgo: 1,
      hour: 19,
      minute: 30,
      sender: _officeUid,
      text: 'Elinize sağlık, çok güzel! Yarın öğle yemeğinin fotoğrafını da '
          'bekliyorum.');
  await _addMessage(db, chatId, 'm1',
      hour: 8,
      minute: 40,
      sender: _officeUid,
      text: 'Günaydın $firstName Hanım, öğünlerinizin fotoğrafını göndermeyi '
          'unutmayın. Su hedefiniz bugün de 2,5 litre.');
  await _addMessage(db, chatId, 'm2',
      hour: 12, minute: 46, sender: chatId, text: 'Öğün: Öğle', photo: true);
  await _addMessage(db, chatId, 'm3',
      hour: 12,
      minute: 47,
      sender: chatId,
      text: 'Izgara tavuk ve salata yedim, yanında 2 dilim tam buğday '
          'ekmeği. Uygun mu?');
}

Future<void> _setIosAppOnMac(bool value) async {
  const MethodChannel platformInfo = MethodChannel('ngy_app/platform_info');
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
      platformInfo, (MethodCall call) async => value);
  await loadIosAppOnMac();
  messenger.setMockMethodCallHandler(platformInfo, null);
}

Future<void> _settleChat(WidgetTester tester) async {
  for (int round = 0; round < 4; round++) {
    for (int i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
  }
  for (int i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<FakeFirebaseFirestore> _pumpChat(
  WidgetTester tester, {
  required String chatId,
  required String name,
  bool withDiet = true,
}) async {
  await _setIosAppOnMac(false);
  final Uint8List? photo = await tester.runAsync(_lunchPhoto);
  MealPhotoLoader.instance
    ..client = MockClient((request) async => http.Response.bytes(photo!, 200,
        headers: {'content-type': 'image/png'}))
    ..cacheDirectory = null;

  final FakeFirebaseFirestore db = FakeFirebaseFirestore();
  await _seedChat(db, chatId, name.split(' ').first);
  if (withDiet) await _addDiet(db, chatId);
  final PagedFakeChat chat = PagedFakeChat(db, currentUid: _officeUid);
  addTearDown(chat.dispose);

  await tester.pumpWidget(_guideApp(
    [
      ChangeNotifierProvider<ChatManager>.value(value: chat),
      ChangeNotifierProvider<MealManager>(create: (_) => MealManager()),
      ChangeNotifierProvider<DietProvider>(
          create: (_) => DietProvider(db: db)),
      ChangeNotifierProvider<SpecialLinesProvider>(
          create: (_) => _FakeSpecialLines()),
    ],
    ChatPage(overrideChatId: chatId, userDisplayName: name),
  ));
  await _settleChat(tester);
  return db;
}

final Finder _dietButton = find.widgetWithText(LabeledActionButton, 'Diyet');

Finder _inPanel(Finder matching) => find
    .descendant(of: find.byType(ChatDietPanel), matching: matching)
    .first;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('tr_TR');
    await _loadFonts();
  });

  _guideTest('Doküman Kontrol: not ekleme, düzenleme, tarih ve silme akışı',
      (WidgetTester tester) async {
    _useScreen(tester, const Size(1280, 820));
    final _Env env = _Env();
    addTearDown(env.notifications.dispose);
    await env.addCustomers();
    await tester.pumpWidget(
        _guideApp(env.providers, const DocumentControlPage()));
    await tester.pumpAndSettle();
    await _check(tester);
    await _shot(tester, 'dk_01_not_sutunu', marks: {
      '1': find.text('NOT').first,
      '2': _addNoteOf(_ayse),
    });

    await tester.tap(_addNoteOf(_ayse));
    await tester.pumpAndSettle();
    await _shot(tester, 'dk_02_bos_pencere', focus: _dialogBox, marks: {
      '1': _inDialog(find.byType(TextField)),
      '2': _dateTile(),
      '3': _saveButton,
    });

    final DateTime given = _day(10);
    await tester.enterText(_inDialog(find.byType(TextField)),
        'Hatırlatma yapıldı. ${_onDay(given)} kan tahlili yaptıracak.');
    await tester.pump();
    await _shot(tester, 'dk_03_not_yazildi', focus: _dialogBox, marks: {
      '1': _inDialog(find.byType(TextField)),
      '2': _dateTile(),
    });

    await tester.tap(_dateTile());
    await tester.pumpAndSettle();
    await _typePickerDate(tester, given);
    await _shot(tester, 'dk_04_tarih_secici',
        focus: _dialogBox,
        marks: {
          '1': find.descendant(
              of: find.byType(DatePickerDialog),
              matching: find.byType(TextField)),
          '2': find.descendant(
              of: find.byType(DatePickerDialog),
              matching: find.text('Tamam')),
        });

    await _confirmPicker(tester);
    await _shot(tester, 'dk_05_tarih_girildi', focus: _dialogBox, marks: {
      '1': _dateTile(),
      '2': find.textContaining('dahil bu danışan için'),
      '3': _saveButton,
    });
    await _shot(tester, 'dk_05b_not_ve_tarih', focus: _dialogBox, marks: {
      '1': _inDialog(find.byType(TextField)),
      '2': _dateTile(),
      '3': _saveButton,
    });

    await _save(tester);
    tester.view.physicalSize = const Size(860, 820) * 2;
    await tester.pumpAndSettle();
    await _shot(tester, 'dk_06_kaydedildi', focus: _dialogBox);
    tester.view.physicalSize = const Size(1280, 820) * 2;
    await tester.pumpAndSettle();
    await _closeInfo(tester);
    await _shot(tester, 'dk_07_satirda_not', marks: {
      '1': _noteOf(_ayse),
      '2': find.textContaining('o güne kadar hatırlatma yok'),
      '3': _inRow(_ayse, find.textContaining('gün geçti')),
    });

    await _setNoteTime(tester, env, 'ayse', 10, 15);
    await tester.tap(_noteOf(_ayse));
    await tester.pumpAndSettle();
    await _shot(tester, 'dk_08_duzenleme_penceresi', focus: _dialogBox, marks: {
      '1': _textRect(tester, find.textContaining('Son düzenleme:')),
      '2': _inDialog(find.byType(TextField)),
      '3': find.widgetWithText(TextButton, 'Notu Sil'),
    });

    final DateTime moved = _day(17);
    await tester.enterText(
        _inDialog(find.byType(TextField)),
        'Hatırlatma yapıldı. Danışan tahlili ${_toDay(moved)} erteledi, '
        'sonuçları sohbetten gönderecek.');
    await tester.tap(_dateTile());
    await tester.pumpAndSettle();
    await _typePickerDate(tester, moved);
    await _confirmPicker(tester);
    await _shot(tester, 'dk_09_not_ve_tarih_degisti',
        focus: _dialogBox,
        marks: {
          '1': _inDialog(find.byType(TextField)),
          '2': _dateTile(),
          '3': find.byTooltip('Tarihi kaldır'),
        });

    await _save(tester);
    await _closeInfo(tester);
    await _shot(tester, 'dk_10_satir_guncellendi', marks: {
      '1': _noteOf(_ayse),
    });

    await _setNoteTime(tester, env, 'ayse', 14, 40);
    await tester.tap(_noteOf(_ayse));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tarihi kaldır'));
    await tester.pump();
    await _shot(tester, 'dk_11_tarih_kaldirildi', focus: _dialogBox, marks: {
      '1': _dateTile(),
      '2': find.textContaining('Tarih girmezseniz yalnızca not'),
    });

    await _save(tester);
    await _shot(tester, 'dk_12_tarih_kaldirildi_bilgi', focus: _dialogBox);
    await _closeInfo(tester);
    await _shot(tester, 'dk_13_tarihsiz_not', marks: {
      '1': _noteOf(_ayse),
    });

    await _setNoteTime(tester, env, 'ayse', 16, 5);
    await tester.tap(_noteOf(_ayse));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Notu Sil'));
    await tester.pumpAndSettle();
    await _shot(tester, 'dk_14_silme_onayi',
        focus: _dialogBox,
        marks: {
          '1': find.descendant(
              of: find.byType(AlertDialog).last, matching: find.text('Sil')),
        });

    await tester.tap(find.descendant(
        of: find.byType(AlertDialog).last, matching: find.text('Sil')));
    await _settle(tester);
    await _closeInfo(tester);
    await _shot(tester, 'dk_15_not_silindi', marks: {
      '1': _addNoteOf(_ayse),
    });
  });

  _guideTest('Doküman Kontrol: farklı not durumları',
      (WidgetTester tester) async {
    _useScreen(tester, const Size(1280, 1320));
    final _Env env = _Env();
    addTearDown(env.notifications.dispose);
    await env.addCustomers();
    await env.addVariedNotes();
    await tester.pumpWidget(
        _guideApp(env.providers, const DocumentControlPage()));
    await tester.pumpAndSettle();
    await _check(tester);
    await _shot(tester, 'dk_16_farkli_durumlar', marks: {
      '1': _noteOf(_ayse),
      '2': _noteOf(_mehmet),
      '3': _noteOf(_selin),
      '4': _addNoteOf(_elif),
    });
  });

  _guideTest('Doküman Kontrol: telefon görünümü', (WidgetTester tester) async {
    _useScreen(tester, const Size(390, 844), ratio: 3);
    final _Env env = _Env();
    addTearDown(env.notifications.dispose);
    await env.addCustomers();
    await env.addVariedNotes();
    await tester.pumpWidget(
        _guideApp(env.providers, const DocumentControlPage()));
    await tester.pumpAndSettle();
    await _check(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -560));
    await tester.pumpAndSettle();
    await _shot(tester, 'dk_17_telefon', marks: {
      '1': _noteOf(_ayse),
      '2': _noteOf(_mehmet),
    });
  });

  _guideTest('Danışan Detay: kan tahlili kartındaki not',
      (WidgetTester tester) async {
    _useScreen(tester, const Size(640, 560));
    final _Env env = _Env();
    addTearDown(env.notifications.dispose);
    await env.addCustomers();
    await env.addVariedNotes();
    Widget card(String userId, String name) => Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: BloodTestStatusCard(
              userId: userId,
              footer: BloodTestNoteSection(userId: userId, customerName: name),
            ),
          ),
        );

    await tester.pumpWidget(_guideApp(env.providers, card('ayse', _ayse)));
    await tester.pumpAndSettle();
    await _shot(tester, 'detay_01_kart_not',
        focus: find.byType(BloodTestStatusCard),
        marks: {
          '1': find.byType(BloodTestNoteSection),
          '2': find.widgetWithText(LabeledActionButton, 'Düzenle'),
        });

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_guideApp(env.providers, card('elif', _elif)));
    await tester.pumpAndSettle();
    await _shot(tester, 'detay_02_kart_notsuz',
        focus: find.byType(BloodTestStatusCard),
        marks: {
          '1': find.widgetWithText(LabeledActionButton, 'Not ekle'),
        });
  });

  _guideTest('Dokümanlar: verilen tarih 3 ay hatırlatmasını erteler',
      (WidgetTester tester) async {
    _useScreen(tester, const Size(1100, 820));
    final _Env env = _Env();
    addTearDown(env.notifications.dispose);
    final DocumentReference<Map<String, dynamic>> user =
        env.db.collection('users').doc('ayse');
    await user.set({
      'name': 'Ayşe',
      'surname': 'Yılmaz',
      'email': 'ayse@ornek.com',
      'role': 'customer',
      UserModel.bloodTestPresentField: false,
    });
    await user.collection('subscriptions').add({'status': 'active'});
    await user.collection('tests').doc('eski').set({
      TestAttachment.urlField: 'https://ornek.com/tahlil.pdf',
      TestAttachment.fileNameField: 'kan_tahlili_eylul.pdf',
      TestAttachment.uploadTimeField: Timestamp.fromDate(
          _day(-98).add(const Duration(hours: 11, minutes: 5))),
      TestAttachment.storagePathField: '',
      TestAttachment.contentTypeField: 'application/pdf',
      TestAttachment.isImageField: false,
    });
    await env.addNote('ayse',
        'Hatırlatma yapıldı. ${_onDay(_day(10))} kan tahlili yaptıracak.',
        waitUntil: _day(10));
    await tester.pumpWidget(_guideApp(
      env.providers,
      const Scaffold(body: TestsTab(userId: 'ayse', userName: _ayse)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Diğer (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey<String>('eski')),
        matching: find.byTooltip('Düzenle')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kan Tahlili sekmesine taşı'));
    await tester.pumpAndSettle();
    await _typePickerDate(tester, _day(-100));
    await _confirmPicker(tester);
    await _shot(tester, 'dok_01_hatirlatma_onizleme',
        focus: _dialogBox,
        marks: {
          '1': find.textContaining('dahil hatırlatma yapılmaz'),
        });

    await tester.tap(find.text('Kan Tahlili\'ne Taşı'));
    await _settle(tester);
    await _shot(tester, 'dok_02_ertelendi_bilgi', focus: _dialogBox, marks: {
      '1': find.textContaining('ertelendi'),
    });
  });

  _guideTest('Zil: verilen tarih geçince düşen hatırlatma',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    _useScreen(tester, const Size(420, 760), ratio: 3);
    final _Env env = _Env();
    addTearDown(env.notifications.dispose);
    final DateTime ayseTest = _day(-104);
    final DateTime paused = _day(-2);
    final DateTime mehmetTest = _day(-131);
    final CollectionReference<Map<String, dynamic>> notifications =
        env.db.collection(AdminNotificationsProvider.collectionName);
    await notifications
        .doc(AdminNotification.bloodTestHeldReminderId(
            'ayse', ayseTest, paused))
        .set({
      AdminNotification.typeField:
          AdminNotificationType.bloodTestReminder.value,
      AdminNotification.titleField:
          AdminNotification.bloodTestHeldReminderTitle,
      AdminNotification.bodyField: AdminNotification.bloodTestHeldReminderBody(
          _ayse, ayseTest, paused),
      AdminNotification.fireAtField: Timestamp.fromDate(
          BloodTestReminderSchedule.resumeAfterPause(paused)),
      AdminNotification.userIdField: 'ayse',
      AdminNotification.userNameField: _ayse,
      AdminNotification.testDateField: calendarDayToTimestamp(ayseTest),
      AdminNotification.stageField: BloodTestReminderStage.dueDay.value,
      AdminNotification.pausedThroughField: calendarDayToTimestamp(paused),
      AdminNotification.readByField: <String, Object>{},
    });
    await notifications
        .doc(AdminNotification.bloodTestReminderId(
            'mehmet', mehmetTest, BloodTestReminderStage.dueDay))
        .set({
      AdminNotification.typeField:
          AdminNotificationType.bloodTestReminder.value,
      AdminNotification.titleField: AdminNotification.bloodTestReminderTitle(
          BloodTestReminderStage.dueDay),
      AdminNotification.bodyField: AdminNotification.bloodTestReminderBody(
          _mehmet, mehmetTest, BloodTestReminderStage.dueDay),
      AdminNotification.fireAtField: Timestamp.fromDate(
          BloodTestReminderSchedule.fireTime(
              mehmetTest, BloodTestReminderStage.dueDay)),
      AdminNotification.userIdField: 'mehmet',
      AdminNotification.userNameField: _mehmet,
      AdminNotification.testDateField: calendarDayToTimestamp(mehmetTest),
      AdminNotification.stageField: BloodTestReminderStage.dueDay.value,
      AdminNotification.readByField: <String, Object>{_admin: Timestamp.now()},
    });
    final Object owner = Object();
    env.notifications.start(_admin, owner: owner);

    await tester.pumpWidget(_guideApp(
      env.providers,
      Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => openAdminNotificationCenter(context,
                  initialTab: AdminNotificationTab.system),
              child: const Text('Zil'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Zil'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await _shot(tester, 'zil_01_ertelenen_hatirlatma', marks: {
      '1': find.text(AdminNotification.bloodTestHeldReminderTitle),
    });
    env.notifications.release(owner);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  _guideTest('Kan Tahlili Test: tarama önizlemesi verilen tarihi bekleyenler',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    _useScreen(tester, const Size(720, 640));
    final _Env env = _Env();
    addTearDown(env.notifications.dispose);
    await env.addCustomer(const _Customer('elif', 'Elif', 'Şahin',
        createdDaysAgo: 24));
    await env.addCustomer(const _Customer('burak', 'Burak', 'Arslan',
        createdDaysAgo: 40));
    await env.addNote('elif',
        'Hatırlatma yapıldı. ${_onDay(_day(10))} kan tahlili yaptıracak.',
        waitUntil: _day(10));
    final FeatureTestChecklist checklist =
        FeatureTestChecklist(platform: TargetPlatform.android);
    addTearDown(checklist.dispose);
    await tester.pumpWidget(_guideApp(
      env.providers,
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: FeatureTestToolPanel(
            tool: FeatureTestTool.scanPreview,
            color: const Color(0xFFF57C00),
            checklist: checklist,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Önizle'));
    await _settle(tester);
    await _shot(tester, 'tarama_01_bekleyenler',
        focus: find.byType(FeatureTestToolPanel),
        marks: {
          '1': find.textContaining('Danışanın verdiği tarihi bekleyenler'),
          '2': find.textContaining('listeye dönüş'),
        });
  });

  _guideTest('Sohbet: geniş ekranda Diyet paneli', (WidgetTester tester) async {
    _useScreen(tester, const Size(1280, 800));
    await _pumpChat(tester, chatId: 'ayse', name: _ayse);
    await _shot(tester, 'sohbet_01_diyet_dugmesi', marks: {
      '1': _dietButton,
    });

    await tester.tap(_dietButton);
    await _settleChat(tester);
    await _shot(tester, 'sohbet_02_panel_acik', marks: {
      '1': _inPanel(find.textContaining('Yüklenme:')),
      '2': _inPanel(find.text(Meals.lunch.displayLabel)),
      '3': find.byTooltip(ChatDietPanel.closeTooltip),
    });

    await tester.tap(_inPanel(find.text(Meals.lunch.displayLabel)));
    await _settleChat(tester);
    await tester.enterText(
        find.byType(TextField).first,
        'Elinize sağlık! Ekmeği diyetinizdeki gibi 1 dilimde tutalım, '
        'yanına 1 kase yoğurt ekleyin.');
    await _settleChat(tester);
    await _shot(tester, 'sohbet_03_ogun_karsilastirma', marks: {
      '1': find.byType(MealThumbnailImage).first,
      '2': _inPanel(find.text('1 dilim tam buğday ekmeği')),
      '3': find.byType(TextField).first,
    });
  });

  _guideTest('Sohbet: telefonda Diyet alttan açılır',
      (WidgetTester tester) async {
    _useScreen(tester, const Size(390, 844), ratio: 3);
    await _pumpChat(tester, chatId: 'ayse', name: _ayse);
    await _shot(tester, 'sohbet_04_telefon_dugme', marks: {
      '1': _dietButton,
    });

    await tester.tap(_dietButton);
    await _settleChat(tester);
    await tester.tap(_inPanel(find.text(Meals.lunch.displayLabel)));
    await _settleChat(tester);
    await _shot(tester, 'sohbet_05_telefon_alt_pencere', marks: {
      '1': _inPanel(find.text(Meals.lunch.displayLabel)),
      '2': find.byTooltip(ChatDietPanel.closeTooltip),
    });
  });

  _guideTest('Sohbet: diyeti olmayan danışan', (WidgetTester tester) async {
    _useScreen(tester, const Size(1280, 800));
    await _pumpChat(tester, chatId: 'elif', name: _elif, withDiet: false);
    await tester.tap(_dietButton);
    await _settleChat(tester);
    await _shot(tester, 'sohbet_06_diyet_yok',
        focus: find.byType(ChatDietPanel),
        marks: {
          '1': find.text(ChatDietPanel.emptyText),
        });
  });
}
