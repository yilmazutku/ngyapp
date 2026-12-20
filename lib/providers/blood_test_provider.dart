import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

import '../models/admin_notification.dart';
import '../models/blood_test_note.dart';
import '../models/blood_test_scan.dart';
import '../models/blood_test_status.dart';
import '../models/subs_model.dart';
import '../models/test_attachment.dart';
import '../models/user_model.dart';
import '../utils/calendar_day.dart';
import '../utils/date_formatter.dart';
import '../utils/search_text.dart';
import 'admin_notifications_provider.dart';
import 'test_provider.dart';

class BloodTestProvider extends ChangeNotifier with WidgetsBindingObserver {
  BloodTestProvider({
    required AdminNotificationsProvider notifications,
    FirebaseFirestore? db,
    Stream<String>? packageStatusChanges,
    String? Function()? currentUid,
  })  : _notifications = notifications,
        _dbOverride = db,
        _currentUidOverride = currentUid {
    _packageStatusSubscription =
        packageStatusChanges?.listen(_onPackageStatusChanged);
  }

  StreamSubscription<String>? _packageStatusSubscription;

  final AdminNotificationsProvider _notifications;
  final FirebaseFirestore? _dbOverride;
  final String? Function()? _currentUidOverride;

  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;

  String? get _currentUid => _currentUidOverride != null
      ? _currentUidOverride()
      : FirebaseAuth.instance.currentUser?.uid;

  static const int _checkConcurrency = 16;

  static const Duration _startupDelay = Duration(seconds: 20);

  static const Duration _retryDelay = Duration(minutes: 30);

  static const String _usersCollection = 'users';
  static const String _roleField = 'role';
  static const String _customerRole = 'customer';
  static const String _createDateField = 'createDate';
  static const String _legacyCreatedAtField = 'createdAt';
  static const String _removalRequestedField = 'isUserRequestedRemoval';
  static const String _subscriptionsCollection = 'subscriptions';
  static const String _subscriptionStatusField = 'status';

  static const String _stateCollection = 'adminState';
  static const String _stateDocId = 'bloodTests';
  static const String _presenceInitializedAtField = 'presenceInitializedAt';
  static const String _presenceFromDocumentsAtField = 'presenceFromDocumentsAt';
  static const String _lastScanDayField = 'lastScanDay';
  static const String _activeWeeklyScanDayField = 'activeWeeklyScanDay';
  static const String _lastScanAtField = 'lastScanAt';
  static const String _lastScanByField = 'lastScanBy';

  static const int _batchLimit = 450;

  CollectionReference<Map<String, dynamic>> get _users =>
      _db.collection(_usersCollection);

  DocumentReference<Map<String, dynamic>> get _stateDoc =>
      _db.collection(_stateCollection).doc(_stateDocId);

  CollectionReference<Map<String, dynamic>> get _noteCollection =>
      _db.collection(BloodTestNote.collection);

  final Map<String, BloodTestNote> _notes = {};

  BloodTestNote? noteOf(String userId) => _notes[userId];

  Future<Map<String, BloodTestNote>> fetchNotes({
    bool fromServer = false,
  }) async {
    final QuerySnapshot<Map<String, dynamic>> snapshot = await _noteCollection
        .get(fromServer ? const GetOptions(source: Source.server) : null);
    _notes
      ..clear()
      ..addAll({
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
            in snapshot.docs)
          if (BloodTestNote.fromDocument(doc) case final BloodTestNote note)
            doc.id: note,
      });
    notifyListeners();
    return Map<String, BloodTestNote>.of(_notes);
  }

  Future<BloodTestNote?> fetchNote(String userId) async {
    final BloodTestNote? note =
        BloodTestNote.fromDocument(await _noteCollection.doc(userId).get());
    _cacheNote(userId, note);
    return note;
  }

  Future<BloodTestNote?> saveNote({
    required String userId,
    required String text,
    DateTime? waitUntil,
  }) async {
    final String trimmed = text.trim();
    if (trimmed.isEmpty && waitUntil == null) {
      await deleteNote(userId);
      return null;
    }
    final DateTime? day = waitUntil == null
        ? null
        : DateTime(waitUntil.year, waitUntil.month, waitUntil.day);
    await _noteCollection.doc(userId).set({
      BloodTestNote.textField: trimmed,
      BloodTestNote.waitUntilField:
          day == null ? null : calendarDayToTimestamp(day),
      BloodTestNote.updatedAtField: FieldValue.serverTimestamp(),
      BloodTestNote.updatedByField: _currentUid,
    });
    final BloodTestNote note = BloodTestNote(
      userId: userId,
      text: trimmed,
      waitUntil: day,
      updatedAt: DateTime.now(),
    );
    _cacheNote(userId, note);
    return note;
  }

  Future<void> deleteNote(String userId) async {
    await _noteCollection.doc(userId).delete();
    _cacheNote(userId, null);
  }

  void _cacheNote(String userId, BloodTestNote? note) {
    if (note == null) {
      _notes.remove(userId);
    } else {
      _notes[userId] = note;
    }
    notifyListeners();
  }

  Future<void> setBloodTestPresent({
    required String userId,
    required bool present,
  }) async {
    await _users.doc(userId).update({UserModel.bloodTestPresentField: present});
    notifyListeners();
  }

  Future<BloodTestReminderSync> syncReminders({
    required String userId,
    required String userName,
  }) async {
    final List<TestAttachment> bloodTests = await _bloodTestsOf(userId);
    final BloodTestNote? note = await fetchNote(userId);
    final BloodTestReminderSync sync =
        await _notifications.syncBloodTestReminders(
      userId: userId,
      userName: userName,
      testDates: TestAttachment.reminderWishesOf(bloodTests),
      remindersAllowed: await hasActiveWeeklyPackage(userId),
      pausedThrough: note?.waitUntil,
    );
    await setBloodTestPresent(userId: userId, present: sync.hasBloodTests);
    return sync;
  }

  Future<BloodTestReminderSync?> refreshRemindersOf(String userId) async {
    final DocumentSnapshot<Map<String, dynamic>> snapshot =
        await _users.doc(userId).get();
    if (!snapshot.exists) return null;
    final UserModel user = UserModel.fromDocument(snapshot);
    if (user.role != _customerRole) return null;
    return syncReminders(
      userId: userId,
      userName: _notificationCustomerOf(user).name,
    );
  }

  Future<void> _onPackageStatusChanged(String userId) async {
    try {
      await refreshRemindersOf(userId);
    } catch (e) {
      return;
    }
  }

  Future<void> _dropRemindersOfInactiveCustomers(DateTime now) async {
    final List<String> userIds =
        (await _notifications.pendingBloodTestReminderUserIds(now)).toList();
    for (int start = 0; start < userIds.length; start += _checkConcurrency) {
      await Future.wait([
        for (final String userId
            in userIds.skip(start).take(_checkConcurrency))
          hasActiveWeeklyPackage(userId).then((bool active) async {
            if (!active) await refreshRemindersOf(userId);
          }),
      ]);
    }
  }

  Future<List<TestAttachment>> _bloodTestsOf(
    String userId, {
    bool fromServer = false,
  }) async {
    final QuerySnapshot<Map<String, dynamic>> snapshot = await _users
        .doc(userId)
        .collection(TestProvider.testsCollection)
        .where(TestAttachment.isBloodTestField, isEqualTo: true)
        .get(fromServer ? const GetOptions(source: Source.server) : null);
    return [
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in snapshot.docs)
        TestAttachment.fromMap(doc.id, doc.data()),
    ];
  }

  static final DateTime _listedSinceAlways = DateTime.utc(1970);

  static DateTime? missingBloodTestListedFrom(
    UserModel user, {
    required DateTime? createdAt,
    required bool removalRequested,
  }) {
    if (user.role != _customerRole || user.hasBloodTest) return null;
    if (removalRequested || user.isExcludedFromActiveCustomers) return null;
    return BloodTestStatus.firstTestDeadline(createdAt) ?? _listedSinceAlways;
  }

  static bool isMissingBloodTest(
    UserModel user, {
    required DateTime? createdAt,
    required bool removalRequested,
    required DateTime now,
  }) {
    final DateTime? listedFrom = missingBloodTestListedFrom(
      user,
      createdAt: createdAt,
      removalRequested: removalRequested,
    );
    return listedFrom != null && !listedFrom.isAfter(now);
  }

  static NotificationCustomer _notificationCustomerOf(UserModel user) =>
      NotificationCustomer(
        userId: user.userId,
        name: user.fullName.isEmpty ? user.email : user.fullName,
      );

  static DateTime? _createdAtOf(Map<String, dynamic> data) {
    final Object? raw = data[_createDateField] ?? data[_legacyCreatedAtField];
    return raw is Timestamp ? raw.toDate() : null;
  }

  static List<_CustomerRecord> _recordsOf(
      QuerySnapshot<Map<String, dynamic>> snapshot) {
    final List<_CustomerRecord> records = [];
    for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
        in snapshot.docs) {
      final UserModel user;
      try {
        user = UserModel.fromDocument(doc);
      } catch (e) {
        continue;
      }
      final Map<String, dynamic> data = doc.data();
      records.add(_CustomerRecord(
        user: user,
        createdAt: _createdAtOf(data),
        removalRequested: data[_removalRequestedField] == true,
        presenceRecorded: data.containsKey(UserModel.bloodTestPresentField),
      ));
    }
    return records;
  }

  String? _uid;

  Object? _owner;
  Timer? _timer;
  bool _scanning = false;

  String? _scannedDay;

  void startDailyScan(String uid, {required Object owner}) {
    _owner = owner;
    if (_uid == uid) return;
    _stopDailyScan();
    _owner = owner;
    _uid = uid;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer(_startupDelay, _scanIfDue);
  }

  void releaseDailyScan(Object owner) {
    if (identical(_owner, owner)) _stopDailyScan();
  }

  void _stopDailyScan() {
    if (_uid != null) WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _timer = null;
    _uid = null;
    _owner = null;
    _scannedDay = null;
    _lastReport = null;
    _notes.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _scanIfDue();
  }

  @override
  void dispose() {
    _packageStatusSubscription?.cancel();
    _stopDailyScan();
    super.dispose();
  }

  Future<void> _scanIfDue() async {
    final String? uid = _uid;
    if (uid == null || _scanning) return;
    final DateTime now = DateTime.now();
    final String today = DateFormatter.formatIsoDate(now);
    if (_scannedDay == today) {
      _armTimer();
      return;
    }

    _scanning = true;
    bool failed = false;
    try {
      await runDailyScan(uid: uid, now: now);
      if (_uid == uid) _scannedDay = today;
    } catch (e) {
      failed = true;
    } finally {
      _scanning = false;
      _armTimer(retry: failed);
    }
  }

  Future<int?> runDailyScan({
    required String uid,
    required DateTime now,
    bool force = false,
  }) async {
    final String today = DateFormatter.formatIsoDate(now);
    final DocumentSnapshot<Map<String, dynamic>> stateSnapshot =
        await _stateDoc.get(const GetOptions(source: Source.server));
    final Map<String, dynamic> state = stateSnapshot.data() ?? const {};
    if (!force && state[_activeWeeklyScanDayField] == today) return null;

    final Object? initializedAt = state[_presenceInitializedAtField];
    if (initializedAt is! Timestamp) {
      await _initializePresence();
      await _stateDoc.set({
        _presenceInitializedAtField: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } else {
      final Object? lastScanAt = state[_lastScanAtField];
      final DateTime since =
          (lastScanAt is Timestamp ? lastScanAt : initializedAt)
              .toDate()
              .subtract(const Duration(days: 1));
      await _initializePresence(createdSince: since);
    }
    if (state[_presenceFromDocumentsAtField] is! Timestamp) {
      await _alignPresenceWithDocuments();
      await _stateDoc.set({
        _presenceFromDocumentsAtField: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    final Map<String, BloodTestNote> notes = await fetchNotes(fromServer: true);
    final List<NotificationCustomer> missing =
        await _fetchMissing(now, notes);
    if (missing.isNotEmpty) {
      await _notifications.saveMissingBloodTestList(
        day: today,
        customers: missing,
        at: now,
      );
    }
    await _notifications.supersedeMissingBloodTestLists(
      exceptId: missing.isEmpty
          ? null
          : AdminNotification.missingBloodTestsId(today),
    );
    await _dropRemindersOfInactiveCustomers(now);
    await _notifications.rescheduleBloodTestReminders(now);
    await _stateDoc.set({
      _lastScanDayField: today,
      _activeWeeklyScanDayField: today,
      _lastScanAtField: FieldValue.serverTimestamp(),
      _lastScanByField: uid,
    }, SetOptions(merge: true));
    if (_uid == uid) _scannedDay = today;
    return missing.length;
  }

  void _armTimer({bool retry = false}) {
    _timer?.cancel();
    _timer = null;
    if (_uid == null) return;
    final DateTime now = DateTime.now();
    final DateTime next = retry
        ? now.add(_retryDelay)
        : DateTime(now.year, now.month, now.day + 1);
    _timer = Timer(next.difference(now), _scanIfDue);
  }

  Future<void> _initializePresence({DateTime? createdSince}) async {
    final Query<Map<String, dynamic>> query = createdSince == null
        ? _users.where(_roleField, isEqualTo: _customerRole)
        : _users.where(_createDateField,
            isGreaterThanOrEqualTo: Timestamp.fromDate(createdSince));
    final QuerySnapshot<Map<String, dynamic>> snapshot = await query.get();
    final List<DocumentReference<Map<String, dynamic>>> refs = [
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in snapshot.docs)
        if (doc.data()[_roleField] == _customerRole &&
            !doc.data().containsKey(UserModel.bloodTestPresentField))
          doc.reference,
    ];
    for (int start = 0; start < refs.length; start += _batchLimit) {
      final WriteBatch batch = _db.batch();
      for (final DocumentReference<Map<String, dynamic>> ref
          in refs.skip(start).take(_batchLimit)) {
        batch.update(ref, {UserModel.bloodTestPresentField: false});
      }
      await batch.commit();
    }
  }

  Future<void> _alignPresenceWithDocuments() async {
    final QuerySnapshot<Map<String, dynamic>> snapshot = await _users
        .where(_roleField, isEqualTo: _customerRole)
        .get(const GetOptions(source: Source.server));
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> customers =
        snapshot.docs;
    final Map<DocumentReference<Map<String, dynamic>>, bool> changes = {};
    for (int start = 0;
        start < customers.length;
        start += _checkConcurrency) {
      final List<QueryDocumentSnapshot<Map<String, dynamic>>> chunk =
          customers.skip(start).take(_checkConcurrency).toList();
      final List<List<TestAttachment>> bloodTests = await Future.wait([
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in chunk)
          _bloodTestsOf(doc.id, fromServer: true),
      ]);
      for (int i = 0; i < chunk.length; i++) {
        final bool present = bloodTests[i].isNotEmpty;
        if ((chunk[i].data()[UserModel.bloodTestPresentField] == true) !=
            present) {
          changes[chunk[i].reference] = present;
        }
      }
    }
    final List<DocumentReference<Map<String, dynamic>>> refs =
        changes.keys.toList();
    for (int start = 0; start < refs.length; start += _batchLimit) {
      final WriteBatch batch = _db.batch();
      for (final DocumentReference<Map<String, dynamic>> ref
          in refs.skip(start).take(_batchLimit)) {
        batch.update(ref, {UserModel.bloodTestPresentField: changes[ref]});
      }
      await batch.commit();
    }
  }

  Future<List<NotificationCustomer>> _fetchMissing(
    DateTime now,
    Map<String, BloodTestNote> notes,
  ) async {
    final QuerySnapshot<Map<String, dynamic>> snapshot = await _users
        .where(UserModel.bloodTestPresentField, isEqualTo: false)
        .get(const GetOptions(source: Source.server));
    final List<_CustomerRecord> candidates = [
      for (final _CustomerRecord record in _recordsOf(snapshot))
        if (isMissingBloodTest(
              record.user,
              createdAt: record.createdAt,
              removalRequested: record.removalRequested,
              now: now,
            ) &&
            notes[record.user.userId]?.pausesRemindersOn(now) != true)
          record,
    ];
    final List<NotificationCustomer> missing = [
      for (final _CustomerRecord record
          in await _onlyWithActiveWeeklyPackage(candidates))
        _notificationCustomerOf(record.user),
    ];
    missing.sort((a, b) => compareSearchText(a.name, b.name));
    return missing;
  }

  Future<bool> hasActiveWeeklyPackage(String userId) async {
    final QuerySnapshot<Map<String, dynamic>> snapshot = await _users
        .doc(userId)
        .collection(_subscriptionsCollection)
        .where(_subscriptionStatusField,
            isEqualTo: SubActiveStatus.activeWeekly.label)
        .limit(1)
        .get();
    return snapshot.docs.isNotEmpty;
  }

  Future<List<_CustomerRecord>> _onlyWithActiveWeeklyPackage(
      List<_CustomerRecord> records) async {
    final List<_CustomerRecord> active = [];
    for (int start = 0; start < records.length; start += _checkConcurrency) {
      final List<_CustomerRecord> chunk =
          records.skip(start).take(_checkConcurrency).toList();
      final List<bool> flags = await Future.wait([
        for (final _CustomerRecord record in chunk)
          hasActiveWeeklyPackage(record.user.userId),
      ]);
      for (int i = 0; i < chunk.length; i++) {
        if (flags[i]) active.add(chunk[i]);
      }
    }
    return active;
  }

  Future<BloodTestScanPreview> previewScan({required DateTime at}) async {
    final QuerySnapshot<Map<String, dynamic>> snapshot = await _users
        .where(_roleField, isEqualTo: _customerRole)
        .get(const GetOptions(source: Source.server));
    final Map<String, BloodTestNote> notes = await fetchNotes(fromServer: true);
    final List<NotificationCustomer> missing = [];
    final List<BloodTestScanWaiting> waiting = [];
    final List<BloodTestScanWaiting> paused = [];
    final List<_CustomerRecord> records = _recordsOf(snapshot);
    final int unrecordedCount = [
      for (final _CustomerRecord record in records)
        if (!record.presenceRecorded) record,
    ].length;
    final List<_CustomerRecord> candidates = await _onlyWithActiveWeeklyPackage([
      for (final _CustomerRecord record in records)
        if (missingBloodTestListedFrom(
              record.user,
              createdAt: record.createdAt,
              removalRequested: record.removalRequested,
            ) !=
            null)
          record,
    ]);
    for (final _CustomerRecord record in candidates) {
      final UserModel user = record.user;
      final DateTime listedFrom = missingBloodTestListedFrom(
        user,
        createdAt: record.createdAt,
        removalRequested: record.removalRequested,
      )!;
      final BloodTestNote? note = notes[user.userId];
      if (listedFrom.isAfter(at)) {
        waiting.add(BloodTestScanWaiting(
          customer: _notificationCustomerOf(user),
          listedFrom: listedFrom,
        ));
      } else if (note != null && note.pausesRemindersOn(at)) {
        paused.add(BloodTestScanWaiting(
          customer: _notificationCustomerOf(user),
          listedFrom: note.remindersResumeOn!,
        ));
      } else {
        missing.add(_notificationCustomerOf(user));
      }
    }
    missing.sort((a, b) => compareSearchText(a.name, b.name));
    paused.sort((a, b) {
      final int byDate = a.listedFrom.compareTo(b.listedFrom);
      return byDate != 0
          ? byDate
          : compareSearchText(a.customer.name, b.customer.name);
    });
    waiting.sort((a, b) {
      final int byDate = a.listedFrom.compareTo(b.listedFrom);
      return byDate != 0
          ? byDate
          : compareSearchText(a.customer.name, b.customer.name);
    });
    return BloodTestScanPreview(
      at: at,
      missing: missing,
      waiting: waiting,
      paused: paused,
      unrecordedCount: unrecordedCount,
    );
  }

  Future<BloodTestScanState> fetchScanState() async {
    final DocumentSnapshot<Map<String, dynamic>> snapshot =
        await _stateDoc.get(const GetOptions(source: Source.server));
    final Map<String, dynamic> data = snapshot.data() ?? const {};
    final Object? lastScanDay = data[_lastScanDayField];
    final Object? lastScanAt = data[_lastScanAtField];
    final Object? lastScanBy = data[_lastScanByField];
    final Object? initializedAt = data[_presenceInitializedAtField];
    return BloodTestScanState(
      lastScanDay: lastScanDay is String ? lastScanDay : null,
      lastScanAt: lastScanAt is Timestamp ? lastScanAt.toDate() : null,
      lastScanBy: lastScanBy is String ? lastScanBy : null,
      presenceInitializedAt:
          initializedAt is Timestamp ? initializedAt.toDate() : null,
    );
  }

  BloodTestReport? _lastReport;

  BloodTestReport? get lastReport => _lastReport;

  Future<BloodTestReport> checkAllCustomers({
    required DateTime now,
    void Function(int done, int total)? onProgress,
  }) async {
    final QuerySnapshot<Map<String, dynamic>> snapshot = await _users
        .where(_roleField, isEqualTo: _customerRole)
        .get(const GetOptions(source: Source.server));
    await fetchNotes(fromServer: true);
    final List<_CustomerRecord> customers = [
      for (final _CustomerRecord record in _recordsOf(snapshot))
        if (!record.removalRequested &&
            !record.user.isExcludedFromActiveCustomers)
          record,
    ];

    final List<BloodTestStatus> statuses = [];
    int checked = 0;
    onProgress?.call(0, customers.length);
    for (int start = 0;
        start < customers.length;
        start += _checkConcurrency) {
      final List<_CustomerRecord> chunk =
          customers.skip(start).take(_checkConcurrency).toList();
      final List<BloodTestStatus?> results = await Future.wait([
        for (final _CustomerRecord customer in chunk)
          _statusIfActiveWeekly(customer, now),
      ]);
      statuses.addAll(results.whereType<BloodTestStatus>());
      checked += chunk.length;
      onProgress?.call(checked, customers.length);
    }
    statuses.sort(BloodTestStatus.compare);
    final BloodTestReport report =
        BloodTestReport(checkedAt: now, statuses: statuses);
    _lastReport = report;
    notifyListeners();
    return report;
  }

  Future<BloodTestStatus?> _statusIfActiveWeekly(
    _CustomerRecord customer,
    DateTime now,
  ) async {
    if (!await hasActiveWeeklyPackage(customer.user.userId)) return null;
    return _statusOf(customer.user, customer.createdAt, now);
  }

  Future<BloodTestStatus> _statusOf(
    UserModel user,
    DateTime? createdAt,
    DateTime now,
  ) async {
    final List<TestAttachment> bloodTests = await _bloodTestsOf(user.userId);
    return BloodTestStatus.evaluate(
      customer: _notificationCustomerOf(user),
      createdAt: createdAt,
      hasBloodTest: bloodTests.isNotEmpty,
      lastTestDate: TestAttachment.latestTestDate(bloodTests),
      now: now,
    );
  }
}

class _CustomerRecord {
  const _CustomerRecord({
    required this.user,
    required this.createdAt,
    required this.removalRequested,
    required this.presenceRecorded,
  });

  final UserModel user;
  final DateTime? createdAt;
  final bool removalRequested;
  final bool presenceRecorded;
}
