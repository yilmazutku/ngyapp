import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ngy_app/models/admin_notification.dart';
import 'package:ngy_app/models/blood_test_note.dart';
import 'package:ngy_app/models/blood_test_scan.dart';
import 'package:ngy_app/models/test_attachment.dart';
import 'package:ngy_app/providers/admin_notifications_provider.dart';
import 'package:ngy_app/providers/blood_test_provider.dart';
import 'package:ngy_app/utils/calendar_day.dart';
import 'package:ngy_app/utils/date_formatter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('tr_TR'));

  const String admin = 'admin-1';
  const String customer = 'danisan-1';
  const String customerName = 'Ayşe Yılmaz';

  DateTime day(int offset) {
    final DateTime now = DateTime.now();
    return DateTime(now.year, now.month, now.day + offset);
  }

  group('verilen tarih ve 3 ay planı', () {
    final DateTime testDate = DateTime(2026, 9, 25);

    Map<BloodTestReminderStage, DateTime> plan(
            DateTime now, DateTime? pausedThrough) =>
        BloodTestReminderSchedule.plan(testDate, now,
            pausedThrough: pausedThrough);

    test('3 ay verilen tarihten sonra doluyorsa plan değişmez', () {
      final DateTime now = DateTime(2026, 12, 1, 9);
      final DateTime pause = DateTime(2026, 12, 10);
      expect(plan(now, pause), plan(now, null));
      expect(BloodTestReminderSchedule.holdsDueDay(testDate, now, pause),
          isFalse);
    });

    test(
        '3 ay verilen tarih dahil doluyorsa yalnızca bir hatırlatma kalır, o '
        'da ertesi gün 10:30\'da', () {
      final DateTime now = DateTime(2026, 12, 19, 14);
      final DateTime pause = DateTime(2026, 12, 29);
      expect(plan(now, pause), {
        BloodTestReminderStage.dueDay: DateTime(2026, 12, 30, 10, 30),
      });
      expect(BloodTestReminderSchedule.holdsDueDay(testDate, now, pause),
          isTrue);
    });

    test(
        '3 ay verilen tarihin ertesi günü doluyorsa yalnızca bir gün önceki '
        'hatırlatma düşer', () {
      final DateTime now = DateTime(2026, 12, 19, 14);
      final DateTime pause = DateTime(2026, 12, 24);
      expect(plan(now, pause), {
        BloodTestReminderStage.dueDay: DateTime(2026, 12, 25, 10, 30),
      });
      expect(BloodTestReminderSchedule.holdsDueDay(testDate, now, pause),
          isFalse);
    });

    test('ertesi gün 10:30 gelene kadar bekletme sürer, sonra plan normale '
        'döner', () {
      final DateTime pause = DateTime(2026, 12, 29);
      final DateTime morning = DateTime(2026, 12, 30, 9);
      expect(plan(morning, pause), {
        BloodTestReminderStage.dueDay: DateTime(2026, 12, 30, 10, 30),
      });
      expect(BloodTestReminderSchedule.holdsDueDay(testDate, morning, pause),
          isTrue);

      final DateTime noon = DateTime(2026, 12, 30, 12);
      expect(plan(noon, pause), plan(noon, null));
      expect(BloodTestReminderSchedule.holdsDueDay(testDate, noon, pause),
          isFalse);
    });
  });

  group('BloodTestNote', () {
    test('verilen tarih o gün dahil hatırlatmayı durdurur', () {
      final BloodTestNote note = BloodTestNote(
        userId: customer,
        text: 'Hatırlatma yapıldı',
        waitUntil: DateTime(2026, 12, 29),
      );
      expect(note.pausesRemindersOn(DateTime(2026, 12, 19)), isTrue);
      expect(note.pausesRemindersOn(DateTime(2026, 12, 29, 23, 59)), isTrue);
      expect(note.pausesRemindersOn(DateTime(2026, 12, 30)), isFalse);
      expect(note.remindersResumeOn, DateTime(2026, 12, 30));

      const BloodTestNote onlyText =
          BloodTestNote(userId: customer, text: 'Bazı parametreler eksik');
      expect(onlyText.pausesRemindersOn(DateTime(2026, 12, 19)), isFalse);
      expect(onlyText.remindersResumeOn, isNull);
    });

    test('boş kayıt not sayılmaz', () async {
      final FakeFirebaseFirestore db = FakeFirebaseFirestore();
      final DocumentReference<Map<String, dynamic>> ref =
          db.collection(BloodTestNote.collection).doc(customer);
      await ref.set({
        BloodTestNote.textField: '   ',
        BloodTestNote.waitUntilField: null,
      });
      expect(BloodTestNote.fromDocument(await ref.get()), isNull);

      await ref.set({
        BloodTestNote.textField: '',
        BloodTestNote.waitUntilField:
            calendarDayToTimestamp(DateTime(2026, 12, 29)),
      });
      final BloodTestNote? dateOnly =
          BloodTestNote.fromDocument(await ref.get());
      expect(dateOnly?.waitUntil, DateTime(2026, 12, 29));
      expect(dateOnly?.text, isEmpty);
    });
  });

  group('hatırlatma senkronu verilen tarihe uyar', () {
    late FakeFirebaseFirestore db;
    late AdminNotificationsProvider provider;

    setUp(() {
      db = FakeFirebaseFirestore();
      provider = AdminNotificationsProvider(db: db, currentUid: () => admin);
    });

    tearDown(() => provider.dispose());

    CollectionReference<Map<String, dynamic>> notifications() =>
        db.collection(AdminNotificationsProvider.collectionName);

    Future<BloodTestReminderSync> sync(
      Map<DateTime, bool> testDates, {
      DateTime? pausedThrough,
      bool remindersAllowed = true,
    }) =>
        provider.syncBloodTestReminders(
          userId: customer,
          userName: customerName,
          testDates: testDates,
          remindersAllowed: remindersAllowed,
          pausedThrough: pausedThrough,
        );

    Future<List<String>> ids() async => [
          for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
              in (await notifications().get()).docs)
            doc.id,
        ];

    Future<AdminNotification> read(String id) async =>
        AdminNotification.fromDocument(await notifications().doc(id).get())!;

    String baseId(DateTime testDate, BloodTestReminderStage stage) =>
        AdminNotification.bloodTestReminderId(customer, testDate, stage);

    String heldId(DateTime testDate, DateTime pause) =>
        AdminNotification.bloodTestHeldReminderId(customer, testDate, pause);

    test(
        '3 ay verilen tarihe kadar doluyorsa iki hatırlatma tek bir "verilen '
        'tarih geçti" hatırlatmasına dönüşür; tarih kaldırılınca eski hâline '
        'döner', () async {
      final DateTime testDate =
          BloodTestReminderSchedule.testDateDueOnOrAfter(day(3));
      final DateTime due = BloodTestReminderSchedule.dueDay(testDate);
      final DateTime pause = DateTime(due.year, due.month, due.day + 2);
      await sync({testDate: true});
      expect(
          await ids(),
          unorderedEquals([
            baseId(testDate, BloodTestReminderStage.dayBefore),
            baseId(testDate, BloodTestReminderStage.dueDay),
          ]));

      final BloodTestReminderSync paused =
          await sync({testDate: true}, pausedThrough: pause);
      expect(await ids(), [heldId(testDate, pause)]);
      expect(paused.removed, 2);
      expect(paused.written, 1);
      expect(paused.pausedThrough, pause);
      expect(paused.heldUntil(DateTime.now()),
          BloodTestReminderSchedule.resumeAfterPause(pause));

      final AdminNotification held = await read(heldId(testDate, pause));
      expect(held.type, AdminNotificationType.bloodTestReminder);
      expect(held.stage, BloodTestReminderStage.dueDay);
      expect(held.testDate, testDate);
      expect(held.pausedThrough, pause);
      expect(held.userId, customer);
      expect(held.fireAt, BloodTestReminderSchedule.resumeAfterPause(pause));
      expect(held.title, AdminNotification.bloodTestHeldReminderTitle);
      expect(held.body, contains(customerName));
      expect(held.body, contains(DateFormatter.formatNumericDate(pause)));

      final BloodTestReminderSync cleared = await sync({testDate: true});
      expect(cleared.removed, 1);
      expect(cleared.written, 2);
      expect(cleared.heldUntil(DateTime.now()), isNull);
      for (final BloodTestReminderStage stage
          in BloodTestReminderStage.values) {
        expect((await read(baseId(testDate, stage))).fireAt,
            BloodTestReminderSchedule.fireTime(testDate, stage),
            reason: '$stage');
      }
      expect(await ids(), hasLength(2));
    });

    test('3 ay verilen tarihten sonra doluyorsa hatırlatmalar değişmez',
        () async {
      final DateTime testDate = day(-10);
      await sync({testDate: true});
      final List<String> before = await ids();

      final BloodTestReminderSync result =
          await sync({testDate: true}, pausedThrough: day(5));
      expect(await ids(), unorderedEquals(before));
      expect(result.written, 0);
      expect(result.removed, 0);
      expect(result.moved, 0);
      expect(result.heldUntil(DateTime.now()), isNull);
    });

    test(
        'hatırlatması önceden düşmüş danışana verilen tarihin ertesi günü '
        'yeni bir hatırlatma kurulur; tarih değişince o da taşınır', () async {
      final DateTime testDate = day(-100);
      await sync({testDate: true});
      final String dueId = baseId(testDate, BloodTestReminderStage.dueDay);
      expect(await ids(), [dueId]);
      expect((await read(dueId)).isDueAt(DateTime.now()), isTrue);

      final DateTime firstPause = day(5);
      final BloodTestReminderSync first =
          await sync({testDate: true}, pausedThrough: firstPause);
      expect(await ids(),
          unorderedEquals([dueId, heldId(testDate, firstPause)]));
      expect(first.written, 1);
      expect(first.removed, 0);
      expect((await read(heldId(testDate, firstPause))).fireAt,
          BloodTestReminderSchedule.resumeAfterPause(firstPause));

      final DateTime secondPause = day(9);
      final BloodTestReminderSync second =
          await sync({testDate: true}, pausedThrough: secondPause);
      expect(await ids(),
          unorderedEquals([dueId, heldId(testDate, secondPause)]));
      expect(second.removed, 1);
      expect(second.written, 1);
    });

    test(
        'verilen tarihten sonra düşen hatırlatmanın ardından 3 ay hatırlatması '
        'bir daha kurulmaz', () async {
      final DateTime testDate = day(-100);
      final DateTime pause = day(-2);
      final String id = heldId(testDate, pause);
      await notifications().doc(id).set({
        AdminNotification.typeField:
            AdminNotificationType.bloodTestReminder.value,
        AdminNotification.titleField:
            AdminNotification.bloodTestHeldReminderTitle,
        AdminNotification.bodyField:
            AdminNotification.bloodTestHeldReminderBody(
                customerName, testDate, pause),
        AdminNotification.fireAtField: Timestamp.fromDate(
            BloodTestReminderSchedule.resumeAfterPause(pause)),
        AdminNotification.userIdField: customer,
        AdminNotification.userNameField: customerName,
        AdminNotification.testDateField: calendarDayToTimestamp(testDate),
        AdminNotification.stageField: BloodTestReminderStage.dueDay.value,
        AdminNotification.pausedThroughField: calendarDayToTimestamp(pause),
        AdminNotification.readByField: <String, Object>{},
      });

      final BloodTestReminderSync withPastDate =
          await sync({testDate: true}, pausedThrough: pause);
      expect(withPastDate.written, 0);
      expect(await ids(), [id]);

      final BloodTestReminderSync withoutDate = await sync({testDate: true});
      expect(withoutDate.written, 0);
      expect(await ids(), [id]);
    });

    test('paketi Aktif/Haftalık olmayınca bekleyen hatırlatma da kalkar',
        () async {
      final DateTime testDate = day(-100);
      final DateTime pause = day(5);
      await sync({testDate: true}, pausedThrough: pause);
      expect(await ids(), [heldId(testDate, pause)]);

      final BloodTestReminderSync result = await sync({testDate: true},
          pausedThrough: pause, remindersAllowed: false);
      expect(result.removed, 1);
      expect(await ids(), isEmpty);
    });

    test('verilen tarihten önce yeni tahlil yüklenince bekleyen hatırlatma '
        'kalkar, yeni tahlilin hatırlatmaları kurulur', () async {
      final DateTime oldTest = day(-100);
      final DateTime pause = day(5);
      await sync({oldTest: true}, pausedThrough: pause);
      expect(await ids(), [heldId(oldTest, pause)]);

      final DateTime newTest = day(0);
      await sync({oldTest: true, newTest: true}, pausedThrough: pause);
      expect(
          await ids(),
          unorderedEquals([
            baseId(newTest, BloodTestReminderStage.dayBefore),
            baseId(newTest, BloodTestReminderStage.dueDay),
          ]));
    });

    test('günlük taramadaki saat düzeltmesi bekleyen hatırlatmayı 3 ayın '
        'dolduğu güne geri çekmez', () async {
      final DateTime testDate =
          BloodTestReminderSchedule.testDateDueOnOrAfter(day(3));
      final DateTime due = BloodTestReminderSchedule.dueDay(testDate);
      final DateTime pause = DateTime(due.year, due.month, due.day + 2);
      await sync({testDate: true}, pausedThrough: pause);

      expect(await provider.rescheduleBloodTestReminders(DateTime.now()), 0);
      expect((await read(heldId(testDate, pause))).fireAt,
          BloodTestReminderSchedule.resumeAfterPause(pause));
    });
  });

  group('BloodTestProvider notları', () {
    late FakeFirebaseFirestore db;
    late AdminNotificationsProvider notifications;
    late BloodTestProvider bloodTests;

    setUp(() {
      db = FakeFirebaseFirestore();
      notifications =
          AdminNotificationsProvider(db: db, currentUid: () => admin);
      bloodTests = BloodTestProvider(
        db: db,
        notifications: notifications,
        currentUid: () => admin,
      );
    });

    tearDown(() {
      bloodTests.dispose();
      notifications.dispose();
    });

    Future<void> addCustomer(
      String id, {
      required String name,
      required DateTime createDate,
    }) async {
      await db.collection('users').doc(id).set({
        'name': name,
        'surname': 'Yılmaz',
        'email': '$id@x.com',
        'role': 'customer',
        'createDate': Timestamp.fromDate(createDate),
      });
      await db
          .collection('users')
          .doc(id)
          .collection('subscriptions')
          .add({'status': 'active'});
    }

    Future<Map<String, dynamic>?> noteData(String userId) async =>
        (await db.collection(BloodTestNote.collection).doc(userId).get())
            .data();

    Future<List<String>> reminderIds() async {
      final QuerySnapshot<Map<String, dynamic>> snapshot = await db
          .collection(AdminNotificationsProvider.collectionName)
          .where(AdminNotification.typeField,
              isEqualTo: AdminNotificationType.bloodTestReminder.value)
          .get();
      return [
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
            in snapshot.docs)
          doc.id,
      ];
    }

    test('not kaydedilir, başka cihazda okunur, tarihi kaldırılır ve silinir',
        () async {
      final BloodTestNote? saved = await bloodTests.saveNote(
        userId: customer,
        text: '  Hatırlatma yapıldı, 29 Aralık\'ta yaptıracak  ',
        waitUntil: DateTime(2026, 12, 29, 15, 45),
      );
      expect(saved?.text, 'Hatırlatma yapıldı, 29 Aralık\'ta yaptıracak');
      expect(saved?.waitUntil, DateTime(2026, 12, 29));
      expect(bloodTests.noteOf(customer)?.text, saved?.text);

      final Map<String, dynamic> data = (await noteData(customer))!;
      expect(data[BloodTestNote.textField],
          'Hatırlatma yapıldı, 29 Aralık\'ta yaptıracak');
      expect(data[BloodTestNote.waitUntilField],
          calendarDayToTimestamp(DateTime(2026, 12, 29)));
      expect(data[BloodTestNote.updatedByField], admin);
      expect(data[BloodTestNote.updatedAtField], isA<Timestamp>());

      final BloodTestProvider otherDevice =
          BloodTestProvider(db: db, notifications: notifications);
      addTearDown(otherDevice.dispose);
      expect(otherDevice.noteOf(customer), isNull);
      final Map<String, BloodTestNote> fetched = await otherDevice.fetchNotes();
      expect(fetched[customer]?.waitUntil, DateTime(2026, 12, 29));
      expect(otherDevice.noteOf(customer)?.text, saved?.text);

      await bloodTests.saveNote(
          userId: customer, text: 'Bazı parametreler eksik');
      final Map<String, dynamic> revised = (await noteData(customer))!;
      expect(revised[BloodTestNote.textField], 'Bazı parametreler eksik');
      expect(revised[BloodTestNote.waitUntilField], isNull);
      expect(bloodTests.noteOf(customer)?.waitUntil, isNull);

      await bloodTests.deleteNote(customer);
      expect(await noteData(customer), isNull);
      expect(bloodTests.noteOf(customer), isNull);
      expect(await bloodTests.fetchNote(customer), isNull);
    });

    test('boş not kaydedilmez, var olan not silinir', () async {
      await bloodTests.saveNote(userId: customer, text: 'Not');
      expect(await bloodTests.saveNote(userId: customer, text: '   '), isNull);
      expect(await noteData(customer), isNull);
      expect(bloodTests.noteOf(customer), isNull);
    });

    test(
        'hatırlatma senkronu notun tarihini okur; not silinince bekletilen '
        'hatırlatma hemen düşer', () async {
      final DateTime testDate = day(-100);
      await addCustomer(customer,
          name: 'Ayşe', createDate: DateTime(2026, 1, 1));
      await db.collection('users').doc(customer).collection('tests').add({
        TestAttachment.fileNameField: 'tahlil.pdf',
        TestAttachment.isBloodTestField: true,
        TestAttachment.bloodTestDateField: calendarDayToTimestamp(testDate),
        TestAttachment.bloodTestReminderField: true,
      });

      await bloodTests.saveNote(
          userId: customer, text: 'Hatırlatma yapıldı', waitUntil: day(5));
      final BloodTestReminderSync held = await bloodTests.syncReminders(
          userId: customer, userName: customerName);
      expect(held.pausedThrough, day(5));
      expect(await reminderIds(), [
        AdminNotification.bloodTestHeldReminderId(customer, testDate, day(5)),
      ]);

      await bloodTests.deleteNote(customer);
      final BloodTestReminderSync? released =
          await bloodTests.refreshRemindersOf(customer);
      expect(released?.pausedThrough, isNull);
      final String dueId = AdminNotification.bloodTestReminderId(
          customer, testDate, BloodTestReminderStage.dueDay);
      expect(await reminderIds(), [dueId]);
      final AdminNotification due = AdminNotification.fromDocument(await db
          .collection(AdminNotificationsProvider.collectionName)
          .doc(dueId)
          .get())!;
      expect(due.isDueAt(DateTime.now()), isTrue);
    });

    test(
        'verilen tarihi bekleyen danışan günlük "Kan tahlili eksik" listesine '
        'girmez, önizlemede ayrıca görünür; tarih geçince listeye döner',
        () async {
      final DateTime now = DateTime.now();
      final DateTime old = now.subtract(const Duration(days: 60));
      await addCustomer('eksik', name: 'Zeynep', createDate: old);
      await addCustomer('notlu', name: 'Ayşe', createDate: old);
      await addCustomer('yalniz-not', name: 'Can', createDate: old);
      await bloodTests.saveNote(
          userId: 'notlu', text: 'Hatırlatma yapıldı', waitUntil: day(3));
      await bloodTests.saveNote(
          userId: 'yalniz-not', text: 'Bazı parametreler eksik');

      expect(await bloodTests.runDailyScan(uid: admin, now: now), 2);
      final AdminNotification digest = AdminNotification.fromDocument(await db
          .collection(AdminNotificationsProvider.collectionName)
          .doc(AdminNotification.missingBloodTestsId(
              DateFormatter.formatIsoDate(now)))
          .get())!;
      expect(digest.customers.map((c) => c.userId),
          unorderedEquals(['eksik', 'yalniz-not']));

      final BloodTestScanPreview preview =
          await bloodTests.previewScan(at: now);
      expect(preview.missing.map((c) => c.userId),
          unorderedEquals(['eksik', 'yalniz-not']));
      expect(preview.paused.map((p) => p.customer.userId), ['notlu']);
      expect(preview.paused.single.listedFrom, day(4));

      final DateTime dayAfter = DateTime(
          day(4).year, day(4).month, day(4).day, 9);
      final BloodTestScanPreview later =
          await bloodTests.previewScan(at: dayAfter);
      expect(later.missing, hasLength(3));
      expect(later.paused, isEmpty);
      expect(
          await bloodTests.runDailyScan(
              uid: admin, now: dayAfter, force: true),
          3);
    });
  });
}
