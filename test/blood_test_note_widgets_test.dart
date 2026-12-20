import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ngy_app/models/admin_notification.dart';
import 'package:ngy_app/models/blood_test_note.dart';
import 'package:ngy_app/models/test_attachment.dart';
import 'package:ngy_app/models/user_model.dart';
import 'package:ngy_app/pages/document_control_page.dart';
import 'package:ngy_app/providers/admin_notifications_provider.dart';
import 'package:ngy_app/providers/blood_test_provider.dart';
import 'package:ngy_app/providers/test_provider.dart';
import 'package:ngy_app/providers/user_provider.dart';
import 'package:ngy_app/tabs/tests_tab.dart';
import 'package:ngy_app/utils/calendar_day.dart';
import 'package:ngy_app/utils/date_formatter.dart';
import 'package:ngy_app/widgets/blood_test_note_view.dart';
import 'package:ngy_app/widgets/blood_test_reminder_preview.dart';
import 'package:ngy_app/widgets/blood_test_status_card.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('tr_TR'));

  const String admin = 'admin-1';

  late FakeFirebaseFirestore db;
  late AdminNotificationsProvider notifications;

  setUp(() {
    db = FakeFirebaseFirestore();
    notifications = AdminNotificationsProvider(db: db, currentUid: () => admin);
  });

  tearDown(() => notifications.dispose());

  DateTime day(int offset) {
    final DateTime now = DateTime.now();
    return DateTime(now.year, now.month, now.day + offset);
  }

  Future<void> addCustomer(
    String id,
    String name, {
    required int createdDaysAgo,
    bool? present,
  }) async {
    await db.collection('users').doc(id).set({
      'name': name,
      'surname': 'Test',
      'email': '$id@x.com',
      'role': 'customer',
      'createDate': Timestamp.fromDate(
          DateTime.now().subtract(Duration(days: createdDaysAgo))),
      if (present != null) UserModel.bloodTestPresentField: present,
    });
    await db
        .collection('users')
        .doc(id)
        .collection('subscriptions')
        .add({'status': 'active'});
  }

  Future<void> addBloodTest(String userId, DateTime testDate) =>
      db.collection('users').doc(userId).collection('tests').add({
        TestAttachment.fileNameField: 'tahlil.pdf',
        TestAttachment.isBloodTestField: true,
        TestAttachment.bloodTestDateField: calendarDayToTimestamp(testDate),
        TestAttachment.bloodTestReminderField: true,
      });

  Future<void> addNote(String userId, String text, {DateTime? waitUntil}) =>
      db.collection(BloodTestNote.collection).doc(userId).set({
        BloodTestNote.textField: text,
        BloodTestNote.waitUntilField:
            waitUntil == null ? null : calendarDayToTimestamp(waitUntil),
        BloodTestNote.updatedAtField: Timestamp.fromDate(DateTime.now()),
        BloodTestNote.updatedByField: admin,
      });

  Future<Map<String, dynamic>?> noteData(String userId) async =>
      (await db.collection(BloodTestNote.collection).doc(userId).get()).data();

  Future<void> seedDocumentControl() async {
    await addCustomer('eksik', 'Eksik', createdDaysAgo: 20);
    await addCustomer('guncel', 'Guncel', createdDaysAgo: 300, present: true);
    await addBloodTest('guncel', day(-3));
  }

  Future<void> pumpDocumentControl(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AdminNotificationsProvider>.value(
            value: notifications),
        ChangeNotifierProvider(
          create: (_) => BloodTestProvider(
            notifications: notifications,
            db: db,
            currentUid: () => admin,
          ),
        ),
        ChangeNotifierProvider(create: (_) => UserProvider()),
      ],
      child: const MaterialApp(home: DocumentControlPage()),
    ));
    await tester.tap(find.text('Kan tahlillerini kontrol et'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
  }

  Finder inDialog(Finder matching) =>
      find.descendant(of: find.byType(AlertDialog), matching: matching);

  FilledButton saveButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Kaydet'));

  Future<void> typeDate(WidgetTester tester, DateTime date) async {
    final Finder dialog = find.byType(DatePickerDialog);
    final String typed = MaterialLocalizations.of(tester.element(dialog))
        .formatCompactDate(date);
    await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)), typed);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  Future<void> closeInfo(WidgetTester tester, List<String> containing) async {
    expect(find.text('Başarılı'), findsOneWidget);
    for (final String text in containing) {
      expect(find.textContaining(text), findsOneWidget, reason: text);
    }
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Kaydet'));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Doküman Kontrol: not sütunu boş başlar; not ve verilen tarih eklenir, '
      'düzenlenir, tarihi kaldırılır ve silinir', (WidgetTester tester) async {
    await seedDocumentControl();
    await pumpDocumentControl(tester, const Size(1000, 2400));

    expect(find.text('DANIŞAN'), findsNWidgets(2));
    expect(find.text('NOT'), findsNWidgets(2));
    expect(find.text('Not ekle'), findsNWidgets(2));
    expect(find.byType(BloodTestNoteView), findsNothing);

    await tester.tap(find.text('Not ekle').first);
    await tester.pumpAndSettle();
    expect(find.text('Kan Tahlili Notu'), findsOneWidget);
    expect(inDialog(find.text('Eksik Test')), findsOneWidget);
    expect(inDialog(find.text('Notu Sil')), findsNothing);
    expect(saveButton(tester).onPressed, isNull);
    expect(find.textContaining('Tarih girmezseniz yalnızca not kaydedilir'),
        findsOneWidget);

    const String firstText = 'Hatırlatma yapıldı, kan tahlilini yaptıracak.';
    await tester.enterText(inDialog(find.byType(TextField)), firstText);
    await tester.pump();
    expect(saveButton(tester).onPressed, isNotNull);

    final DateTime given = day(10);
    await tester.tap(find.text('Danışanın verdiği tarih (isteğe bağlı)'));
    await tester.pumpAndSettle();
    await typeDate(tester, given);
    expect(inDialog(find.text(DateFormatter.formatLongDate(given))),
        findsOneWidget);
    expect(
        find.textContaining(
            '${DateFormatter.formatLongDate(given)} dahil bu danışan için '
            'kan tahlili hatırlatması yapılmaz'),
        findsOneWidget);
    expect(
        find.textContaining(
            '${DateFormatter.formatLongDate(day(11))} tarihinde yeniden '
            'başlar'),
        findsOneWidget);

    await save(tester);
    await closeInfo(tester, [
      'Not kaydedildi.',
      'dahil bu danışan için kan tahlili hatırlatması yapılmaz',
    ]);
    expect(find.text(firstText), findsOneWidget);
    expect(
        find.textContaining(
            'Verilen tarih: ${DateFormatter.formatNumericDate(given)}'),
        findsOneWidget);
    expect(find.textContaining('o güne kadar hatırlatma yok'), findsOneWidget);
    expect(find.text('Not ekle'), findsOneWidget);
    final Map<String, dynamic> stored = (await noteData('eksik'))!;
    expect(stored[BloodTestNote.textField], firstText);
    expect(stored[BloodTestNote.waitUntilField],
        calendarDayToTimestamp(given));
    expect(stored[BloodTestNote.updatedByField], admin);

    await tester.tap(find.text(firstText));
    await tester.pumpAndSettle();
    expect(find.textContaining('Son düzenleme:'), findsOneWidget);
    expect(inDialog(find.text('Notu Sil')), findsOneWidget);
    await tester.enterText(
        inDialog(find.byType(TextField)), 'Bazı parametreler eksik');
    await save(tester);
    await closeInfo(tester, ['Not kaydedildi.']);
    expect(find.textContaining('dahil bu danışan için'), findsNothing);
    expect(find.text('Bazı parametreler eksik'), findsOneWidget);
    expect(find.text(firstText), findsNothing);
    expect((await noteData('eksik'))![BloodTestNote.textField],
        'Bazı parametreler eksik');

    await tester.tap(find.text('Bazı parametreler eksik'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tarihi kaldır'));
    await tester.pump();
    expect(find.textContaining('Tarih girmezseniz yalnızca not kaydedilir'),
        findsOneWidget);
    await save(tester);
    await closeInfo(tester, [
      'Not kaydedildi.',
      'Danışanın verdiği tarih kaldırıldı',
    ]);
    expect(find.textContaining('Verilen tarih'), findsNothing);
    expect((await noteData('eksik'))![BloodTestNote.waitUntilField], isNull);

    await tester.tap(find.text('Bazı parametreler eksik'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.text('Notu Sil')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Eksik Test için yazılan kan tahlili notu '
        'silinsin mi?'), findsOneWidget);
    await tester.tap(find.text('Sil'));
    await tester.pump();
    await tester.pumpAndSettle();
    await closeInfo(tester, ['Not silindi.']);
    expect(find.byType(BloodTestNoteView), findsNothing);
    expect(find.text('Not ekle'), findsNWidgets(2));
    expect(await noteData('eksik'), isNull);
  });

  testWidgets(
      'Doküman Kontrol: verilen tarih geçmiş not turuncu uyarıyla görünür; '
      'telefonda not satırın altında durur', (WidgetTester tester) async {
    await seedDocumentControl();
    await addNote('eksik', 'Hatırlatma yapıldı', waitUntil: day(-2));
    await addNote('guncel', 'Bazı parametreler eksik');
    await pumpDocumentControl(tester, const Size(420, 2400));

    expect(find.text('NOT'), findsNothing);
    expect(find.text('Hatırlatma yapıldı'), findsOneWidget);
    expect(find.text('Bazı parametreler eksik'), findsOneWidget);
    expect(
        find.textContaining(
            'Verilen tarih geçti: ${DateFormatter.formatNumericDate(day(-2))}'),
        findsOneWidget);
    expect(find.textContaining('hatırlatmalar yeniden başladı'),
        findsOneWidget);
    expect(find.text('Not ekle'), findsNothing);
    final Finder noteBox = find.ancestor(
        of: find.text('Hatırlatma yapıldı'),
        matching: find.byType(BloodTestNoteView));
    final Offset name = tester.getTopLeft(find.text('Eksik Test'));
    expect(tester.getTopLeft(noteBox).dy, greaterThan(name.dy));
    expect(tester.getTopLeft(noteBox).dx, name.dx);

    await tester.tap(find.text('Hatırlatma yapıldı'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Danışanın verdiği tarih '
        '(${DateFormatter.formatLongDate(day(-2))}) geçti'), findsOneWidget);
  });

  testWidgets(
      'danışan detayındaki kan tahlili kartı notu gösterir; not oradan '
      'eklenir ve silinir', (WidgetTester tester) async {
    const String customer = 'danisan-1';
    await addCustomer(customer, 'Ayşe', createdDaysAgo: 30);
    await addNote(customer, 'Bazı parametreler eksik', waitUntil: day(4));
    final TestProvider tests = TestProvider(db: db);
    addTearDown(tests.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<TestProvider>.value(value: tests),
        ChangeNotifierProvider(
          create: (_) => BloodTestProvider(
            notifications: notifications,
            db: db,
            currentUid: () => admin,
          ),
        ),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: BloodTestStatusCard(
            userId: customer,
            footer: BloodTestNoteSection(
              userId: customer,
              customerName: 'Ayşe Test',
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Yüklü değil'), findsOneWidget);
    expect(find.text('Kan tahlili notu'), findsOneWidget);
    expect(find.text('Bazı parametreler eksik'), findsOneWidget);
    expect(
        find.textContaining(
            'Verilen tarih: ${DateFormatter.formatNumericDate(day(4))}'),
        findsOneWidget);

    await tester.tap(find.text('Düzenle'));
    await tester.pumpAndSettle();
    expect(inDialog(find.text('Ayşe Test')), findsOneWidget);
    await tester.tap(inDialog(find.text('Notu Sil')));
    await tester.pumpAndSettle();
    expect(find.textContaining('notu ve danışanın verdiği tarih silinsin mi?'),
        findsOneWidget);
    await tester.tap(find.text('Sil'));
    await tester.pump();
    await tester.pumpAndSettle();
    await closeInfo(tester, [
      'Not silindi.',
      'Danışanın verdiği tarih kaldırıldı',
    ]);
    expect(find.text('Bazı parametreler eksik'), findsNothing);
    expect(await noteData(customer), isNull);

    await tester.tap(find.text('Not ekle'));
    await tester.pumpAndSettle();
    await tester.enterText(
        inDialog(find.byType(TextField)), 'Tahlil sonucu bekleniyor');
    await save(tester);
    await closeInfo(tester, ['Not kaydedildi.']);
    expect(find.text('Tahlil sonucu bekleniyor'), findsOneWidget);
    expect(find.text('Düzenle'), findsOneWidget);
  });

  testWidgets('hatırlatma önizlemesi verilen tarihe kadar bekletmeyi söyler',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            BloodTestReminderPreview(
              testDate: DateTime(2026, 9, 1),
              now: DateTime(2026, 12, 19, 14),
              pausedThrough: DateTime(2026, 12, 29),
            ),
            BloodTestReminderPreview(
              testDate: DateTime(2026, 9, 1),
              now: DateTime(2026, 12, 19, 14),
            ),
          ],
        ),
      ),
    ));

    expect(
        find.textContaining('Danışanın verdiği tarih (29 Aralık 2026) dahil '
            'hatırlatma yapılmaz'),
        findsOneWidget);
    expect(find.textContaining('30 Aralık 2026, 10:30 itibarıyla'),
        findsOneWidget);
    expect(find.textContaining('Bu tahlilin üzerinden 3 ay geçmiş'),
        findsOneWidget);
  });

  testWidgets(
      'Dokümanlar: verilen tarihi olan danışana eski tahlil taşınınca 3 ay '
      'hatırlatması o tarihin ertesi gününe ertelenir',
      (WidgetTester tester) async {
    const String customer = 'danisan-1';
    await db.collection('users').doc(customer).set({
      'name': 'Ayşe',
      'surname': 'Yılmaz',
      'email': 'ayse@x.com',
      'role': 'customer',
      UserModel.bloodTestPresentField: false,
    });
    await db
        .collection('users')
        .doc(customer)
        .collection('subscriptions')
        .add({'status': 'active'});
    await db.collection('users').doc(customer).collection('tests').doc('eski')
        .set({
      TestAttachment.urlField: 'https://example.com/eski.pdf',
      TestAttachment.fileNameField: 'eski.pdf',
      TestAttachment.uploadTimeField: Timestamp.fromDate(DateTime(2026, 1, 5)),
      TestAttachment.storagePathField: '',
      TestAttachment.contentTypeField: 'application/pdf',
      TestAttachment.isImageField: false,
    });
    final DateTime given = day(5);
    await addNote(customer, 'Hatırlatma yapıldı', waitUntil: given);

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => TestProvider(db: db)),
        ChangeNotifierProvider<AdminNotificationsProvider>.value(
            value: notifications),
        ChangeNotifierProvider(
          create: (_) =>
              BloodTestProvider(notifications: notifications, db: db),
        ),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: TestsTab(userId: customer, userName: 'Ayşe Yılmaz'),
        ),
      ),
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
    final DateTime testDate = day(-100);
    await typeDate(tester, testDate);
    expect(
        find.textContaining('Danışanın verdiği tarih '
            '(${DateFormatter.formatLongDate(given)}) dahil hatırlatma '
            'yapılmaz'),
        findsOneWidget);

    await tester.tap(find.text('Kan Tahlili\'ne Taşı'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 ay hatırlatması '
        '${DateFormatter.formatLongDate(day(6))} saat 10:30\'a ertelendi'),
        findsOneWidget);
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();

    final List<String> reminderIds = [
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in (await db
              .collection(AdminNotificationsProvider.collectionName)
              .get())
          .docs)
        doc.id,
    ];
    expect(reminderIds, [
      AdminNotification.bloodTestHeldReminderId(customer, testDate, given),
    ]);
  });
}
