import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/calendar_day.dart';

class BloodTestNote {
  static const String collection = 'bloodTestNotes';
  static const String textField = 'text';
  static const String waitUntilField = 'waitUntil';
  static const String updatedAtField = 'updatedAt';
  static const String updatedByField = 'updatedBy';

  static const int maxLength = 500;

  static const int maxDaysAhead = 365;

  const BloodTestNote({
    required this.userId,
    required this.text,
    this.waitUntil,
    this.updatedAt,
  });

  final String userId;
  final String text;
  final DateTime? waitUntil;
  final DateTime? updatedAt;

  static BloodTestNote? fromDocument(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic>? data = doc.data();
    if (data == null) return null;
    final Object? text = data[textField];
    final Object? waitUntil = data[waitUntilField];
    final Object? updatedAt = data[updatedAtField];
    final BloodTestNote note = BloodTestNote(
      userId: doc.id,
      text: text is String ? text.trim() : '',
      waitUntil:
          waitUntil is Timestamp ? calendarDayFromTimestamp(waitUntil) : null,
      updatedAt: updatedAt is Timestamp ? updatedAt.toDate() : null,
    );
    return note.isEmpty ? null : note;
  }

  bool get isEmpty => text.isEmpty && waitUntil == null;

  bool pausesRemindersOn(DateTime now) {
    final DateTime? waitUntil = this.waitUntil;
    return waitUntil != null &&
        !DateTime(now.year, now.month, now.day).isAfter(waitUntil);
  }

  DateTime? get remindersResumeOn {
    final DateTime? waitUntil = this.waitUntil;
    return waitUntil == null
        ? null
        : DateTime(waitUntil.year, waitUntil.month, waitUntil.day + 1);
  }
}
