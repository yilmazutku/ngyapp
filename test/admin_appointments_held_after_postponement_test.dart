import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:ngy_app/models/appointment_model.dart';
import 'package:ngy_app/models/event_model.dart';
import 'package:ngy_app/models/user_model.dart';
import 'package:ngy_app/pages/admin_appointments_page.dart';
import 'package:ngy_app/providers/appointment_colors_provider.dart';
import 'package:ngy_app/providers/appointment_manager.dart';
import 'package:ngy_app/providers/event_provider.dart';
import 'package:ngy_app/providers/sub_provider.dart';
import 'package:ngy_app/providers/timeslot_manager.dart';
import 'package:ngy_app/providers/user_provider.dart';
import 'package:provider/provider.dart';

class _FakeEventProvider extends EventProvider {
  @override
  Future<List<EventModel>> fetchEventsForDateRange(
          DateTime startDate, DateTime endDate) async =>
      <EventModel>[];
}

class _FakeTimeslotManager extends TimeslotManager {
  @override
  Future<void> backfillBusySlotsOnce() async {}
}

class _FakeUserProvider extends UserProvider {
  @override
  Future<List<UserModel>> fetchAllCustomers(
          {bool forceRefresh = false}) async =>
      <UserModel>[];
}

typedef _Scenario = Future<void> Function(AppointmentManager manager);

final UserModel _ali = UserModel(
  userId: 'u1',
  name: 'Ali',
  surname: 'Veli',
  email: 'u1@test.com',
  password: '',
  role: 'customer',
);

DateTime _weekDay(int index) {
  final DateTime now = DateTime.now();
  return DateTime(
      now.year, now.month, now.day - (now.weekday - DateTime.monday) + index);
}

final DateTime _monday = _weekDay(0);
final DateTime _tuesday = _weekDay(1);
final DateTime _saturday = _weekDay(5);
final DateTime _firstDate =
    DateTime(_tuesday.year, _tuesday.month, _tuesday.day - 7, 10);
final DateTime _postponedDate =
    DateTime(_tuesday.year, _tuesday.month, _tuesday.day, 14);

final DateFormat _dayTitle = DateFormat('d MMMM EEEE', 'tr_TR');
const String _heldCard = '14:00-14:30 Ali Veli $kPostponedMark';
const String _firstDateCard = '10:00-10:30 Ali Veli $kPostponedMark';

AppointmentModel _appointment(AppointmentStatus status,
        {DateTime? postponedDate}) =>
    AppointmentModel(
      appointmentId: 'a1',
      userId: _ali.userId,
      meetingType: MeetingType.f2f,
      appointmentType: AppointmentType.haftalik,
      appointmentDateTime: _firstDate,
      durationMinutes: 30,
      status: status,
      postponedDate: postponedDate,
      postponedBy: postponedDate == null ? null : PostponeSource.user,
      createDate: _firstDate,
    );

Future<void> _plannedThenPostponedThenCompleted(
    AppointmentManager manager) async {
  await manager.addAppointment(_appointment(AppointmentStatus.scheduled));
  await manager.updateAppointment(_appointment(AppointmentStatus.postponed,
      postponedDate: _postponedDate));
  await manager.updateAppointment(_appointment(AppointmentStatus.completed,
      postponedDate: _postponedDate));
}

Future<void> _addedAsPostponedThenCompleted(
    AppointmentManager manager) async {
  await manager.addAppointment(_appointment(AppointmentStatus.postponed,
      postponedDate: _postponedDate));
  await manager.updateAppointment(_appointment(AppointmentStatus.completed,
      postponedDate: _postponedDate));
}

const Map<String, _Scenario> _scenarios = <String, _Scenario>{
  'Planlandı → Ertelendi → Yapıldı': _plannedThenPostponedThenCompleted,
  'doğrudan Ertelendi olarak eklenip Yapıldı': _addedAsPostponedThenCompleted,
};

Future<AppointmentManager> _managerWith(_Scenario scenario) async {
  final FakeFirebaseFirestore db = FakeFirebaseFirestore();
  await db.collection('users').doc(_ali.userId).set(_ali.toMap());
  final AppointmentManager manager =
      AppointmentManager(subProvider: SubProvider(), db: db);
  await scenario(manager);
  return manager;
}

Future<void> _pumpPage(WidgetTester tester, AppointmentManager manager) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AppointmentManager>.value(value: manager),
      ChangeNotifierProvider<EventProvider>(
          create: (_) => _FakeEventProvider()),
      ChangeNotifierProvider<TimeslotManager>(
          create: (_) => _FakeTimeslotManager()),
      ChangeNotifierProvider<UserProvider>(create: (_) => _FakeUserProvider()),
      ChangeNotifierProvider<AppointmentColorsProvider>(
          create: (_) =>
              AppointmentColorsProvider(db: FakeFirebaseFirestore())),
    ],
    child: const MaterialApp(home: AdminAppointmentsPage()),
  ));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  _scenarios.forEach((String name, _Scenario scenario) {
    group('$name (ilk tarih geçen hafta, ertelendiği tarih bu hafta)', () {
      test('takvim sorgusu randevuyu ertelendiği haftada getirir', () async {
        final AppointmentManager manager = await _managerWith(scenario);

        final List<AppointmentModel> thisWeek =
            await manager.fetchAppointmentsWithUsers(
                startDate: _monday, endDate: _saturday);

        expect(thisWeek, hasLength(1));
        final AppointmentModel held = thisWeek.single;
        expect(held.status, AppointmentStatus.completed);
        expect(held.appointmentDateTime, _firstDate);
        expect(held.postponedDate, _postponedDate);
        expect(held.effectiveDateTime, _postponedDate);
        expect(held.user?.fullName, _ali.fullName);
      });

      testWidgets(
          'kart ertelendiği gün ve saatte durur, ilk tarihinin haftasında '
          'görünmez', (WidgetTester tester) async {
        final AppointmentManager manager = await _managerWith(scenario);
        await _pumpPage(tester, manager);

        expect(find.text(_heldCard), findsOneWidget);
        expect(find.text(_firstDateCard), findsNothing);
        final double mondayLeft =
            tester.getTopLeft(find.text(_dayTitle.format(_monday))).dx;
        final double tuesdayLeft =
            tester.getTopLeft(find.text(_dayTitle.format(_tuesday))).dx;
        final double cardLeft = tester.getTopLeft(find.text(_heldCard)).dx;
        expect(cardLeft, greaterThanOrEqualTo(tuesdayLeft - kMainMargin));
        expect(cardLeft, lessThan(tuesdayLeft + (tuesdayLeft - mondayLeft)));

        await tester.tap(find.text('Önceki Hafta'));
        await tester.pumpAndSettle();

        expect(find.text(_dayTitle.format(_firstDate)), findsOneWidget);
        expect(find.textContaining(_ali.fullName), findsNothing);
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant.all());
    });
  });
}
