import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/admin_notification.dart';
import '../models/blood_test_note.dart';
import '../providers/blood_test_provider.dart';
import '../utils/date_formatter.dart';
import '../utils/dialog_utils.dart';
import '../widgets/inline_note.dart';

class BloodTestNoteEdit {
  const BloodTestNoteEdit({required this.text, required this.waitUntil});

  const BloodTestNoteEdit.delete()
      : text = '',
        waitUntil = null;

  final String text;
  final DateTime? waitUntil;

  bool get deletes => text.trim().isEmpty && waitUntil == null;
}

Future<void> editBloodTestNote(
  BuildContext context, {
  required String userId,
  required String customerName,
}) async {
  final BloodTestProvider bloodTests =
      Provider.of<BloodTestProvider>(context, listen: false);
  final BloodTestNote? current = bloodTests.noteOf(userId);
  final BloodTestNoteEdit? edit = await showDialog<BloodTestNoteEdit>(
    context: context,
    builder: (_) => BloodTestNoteDialog(
      customerName: customerName,
      note: current,
    ),
  );
  if (edit == null || !context.mounted) return;

  final bool deleting = edit.deletes;
  final String done = deleting
      ? BloodTestNoteDialog.deletedText
      : BloodTestNoteDialog.savedText;
  final DateTime? oldWaitUntil = current?.waitUntil;
  final LoadingDialog loading = DialogUtils.openLoading(
    context,
    message: deleting
        ? BloodTestNoteDialog.deletingText
        : BloodTestNoteDialog.savingText,
  );
  try {
    final BloodTestNote? saved = deleting
        ? null
        : await bloodTests.saveNote(
            userId: userId,
            text: edit.text,
            waitUntil: edit.waitUntil,
          );
    if (deleting) await bloodTests.deleteNote(userId);

    BloodTestReminderSync? sync;
    String? reminderError;
    if (saved?.waitUntil != oldWaitUntil) {
      try {
        sync = await bloodTests.refreshRemindersOf(userId);
      } catch (e) {
        reminderError = '$done ${BloodTestNoteDialog.reminderFailedText}: $e';
      }
    }

    loading.close();
    if (!context.mounted) return;
    if (reminderError != null) {
      await DialogUtils.openError(
        context,
        title: BloodTestNoteDialog.partialTitle,
        message: reminderError,
      );
      return;
    }
    await DialogUtils.openInfo(
      context,
      title: BloodTestNoteDialog.successTitle,
      message: _savedMessage(
        saved: saved,
        oldWaitUntil: oldWaitUntil,
        sync: sync,
        now: DateTime.now(),
      ),
    );
  } catch (e) {
    loading.close();
    if (!context.mounted) return;
    final String failed = deleting
        ? BloodTestNoteDialog.deleteFailedText
        : BloodTestNoteDialog.saveFailedText;
    await DialogUtils.openError(
      context,
      title: BloodTestNoteDialog.errorTitle,
      message: '$failed: $e',
    );
  } finally {
    loading.close();
  }
}

String _savedMessage({
  required BloodTestNote? saved,
  required DateTime? oldWaitUntil,
  required BloodTestReminderSync? sync,
  required DateTime now,
}) {
  final DateTime? waitUntil = saved?.waitUntil;
  final String done = saved == null
      ? BloodTestNoteDialog.deletedText
      : BloodTestNoteDialog.savedText;
  final List<String> lines = ['$done.'];
  if (waitUntil != oldWaitUntil) {
    if (saved != null && waitUntil != null && saved.pausesRemindersOn(now)) {
      lines.add(BloodTestNoteDialog.pauseExplanation(saved));
      final DateTime? heldUntil = sync?.heldUntil(now);
      if (heldUntil != null) {
        lines.add('Kan tahlilinin 3 ay hatırlatması da '
            '${DateFormatter.formatLongDate(heldUntil)} saat '
            '${DateFormatter.formatTime(heldUntil)}\'a ertelendi.');
      }
    } else if (oldWaitUntil != null && waitUntil == null) {
      lines.add(BloodTestNoteDialog.dateRemovedText);
    }
  }
  return lines.join('\n\n');
}

class BloodTestNoteDialog extends StatefulWidget {
  const BloodTestNoteDialog({
    super.key,
    required this.customerName,
    this.note,
  });

  static const String title = 'Kan Tahlili Notu';
  static const String textLabel = 'Not';
  static const String textHint = 'Örn. Hatırlatma yapıldı, 29 Aralık\'ta '
      'kan tahlili yaptıracak. / Bazı parametreler eksik.';
  static const String dateLabel = 'Danışanın verdiği tarih (isteğe bağlı)';
  static const String noDateText = 'Tarih girilmedi';
  static const String clearDateTooltip = 'Tarihi kaldır';
  static const String datePickerTitle = 'Verilen tarih';
  static const String saveLabel = 'Kaydet';
  static const String cancelLabel = 'Vazgeç';
  static const String deleteLabel = 'Notu Sil';
  static const String deleteConfirmTitle = 'Notu Sil';
  static const String deleteConfirmLabel = 'Sil';
  static const String noDateNote = 'Tarih girmezseniz yalnızca not '
      'kaydedilir; kan tahlili hatırlatmaları değişmez.';
  static const String savingText = 'Not kaydediliyor...';
  static const String deletingText = 'Not siliniyor...';
  static const String successTitle = 'Başarılı';
  static const String partialTitle = 'Kısmen Tamamlandı';
  static const String errorTitle = 'Hata';
  static const String savedText = 'Not kaydedildi';
  static const String deletedText = 'Not silindi';
  static const String saveFailedText = 'Not kaydedilemedi';
  static const String deleteFailedText = 'Not silinemedi';
  static const String reminderFailedText =
      'fakat kan tahlili hatırlatmaları güncellenemedi';
  static const String dateRemovedText = 'Danışanın verdiği tarih kaldırıldı; '
      'kan tahlili hatırlatmaları normal akışına döndü.';

  final String customerName;
  final BloodTestNote? note;

  static String pauseExplanation(BloodTestNote note) {
    final DateTime waitUntil = note.waitUntil!;
    return '${DateFormatter.formatLongDate(waitUntil)} dahil bu danışan için '
        'kan tahlili hatırlatması yapılmaz. Tahlil yüklenmezse hatırlatmalar '
        '${DateFormatter.formatLongDate(note.remindersResumeOn!)} tarihinde '
        'yeniden başlar; danışan Doküman Kontrol listesinde görünmeye devam '
        'eder.';
  }

  static String passedExplanation(DateTime waitUntil) =>
      'Danışanın verdiği tarih '
      '(${DateFormatter.formatLongDate(waitUntil)}) geçti; kan tahlili '
      'hatırlatmaları yeniden başladı. Yeni bir tarih girebilir ya da tarihi '
      'kaldırabilirsiniz.';

  @override
  State<BloodTestNoteDialog> createState() => _BloodTestNoteDialogState();
}

class _BloodTestNoteDialogState extends State<BloodTestNoteDialog> {
  static const double _maxWidth = 520;

  late final TextEditingController _textController =
      TextEditingController(text: widget.note?.text ?? '');
  late DateTime? _waitUntil = widget.note?.waitUntil;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  bool get _hasContent =>
      _textController.text.trim().isNotEmpty || _waitUntil != null;

  Future<void> _pickDate() async {
    final DateTime today = DateUtils.dateOnly(DateTime.now());
    final DateTime? current = _waitUntil;
    final DateTime firstDate =
        current != null && current.isBefore(today) ? current : today;
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: current ?? today,
      firstDate: firstDate,
      lastDate: today.add(const Duration(days: BloodTestNote.maxDaysAhead)),
      helpText: BloodTestNoteDialog.datePickerTitle,
      initialEntryMode: DatePickerEntryMode.input,
    );
    if (picked == null || !mounted) return;
    setState(() => _waitUntil = DateUtils.dateOnly(picked));
  }

  Future<void> _delete() async {
    final String withDate =
        widget.note?.waitUntil == null ? '' : 've danışanın verdiği tarih ';
    final bool confirmed = await DialogUtils.openConfirm(
      context,
      title: BloodTestNoteDialog.deleteConfirmTitle,
      message: '${widget.customerName} için yazılan kan tahlili notu '
          '${withDate}silinsin mi?',
      confirmText: BloodTestNoteDialog.deleteConfirmLabel,
      cancelText: BloodTestNoteDialog.cancelLabel,
    );
    if (!confirmed || !mounted) return;
    DialogUtils.closeOwnRoute(context, const BloodTestNoteEdit.delete());
  }

  void _save() {
    DialogUtils.closeOwnRoute(
      context,
      BloodTestNoteEdit(text: _textController.text, waitUntil: _waitUntil),
    );
  }

  Widget _dateExplanation() {
    final DateTime? waitUntil = _waitUntil;
    if (waitUntil == null) {
      return InlineNote(
        icon: Icons.notifications_none_rounded,
        text: BloodTestNoteDialog.noDateNote,
        color: Colors.blueGrey.shade700,
      );
    }
    final BloodTestNote preview = BloodTestNote(
      userId: '',
      text: '',
      waitUntil: waitUntil,
    );
    if (!preview.pausesRemindersOn(DateTime.now())) {
      return InlineNote(
        icon: Icons.notifications_active_outlined,
        text: BloodTestNoteDialog.passedExplanation(waitUntil),
        color: Colors.orange.shade800,
      );
    }
    return InlineNote(
      icon: Icons.notifications_paused_outlined,
      text: BloodTestNoteDialog.pauseExplanation(preview),
      color: Colors.deepPurple,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final BloodTestNote? note = widget.note;
    final DateTime? updatedAt = note?.updatedAt;
    final DateTime? waitUntil = _waitUntil;
    return AlertDialog(
      title: const Text(BloodTestNoteDialog.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.person_outline_rounded,
                      size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.customerName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (updatedAt != null)
                Padding(
                  padding: const EdgeInsets.only(left: 28, top: 2),
                  child: Text(
                    'Son düzenleme: '
                    '${DateFormatter.formatLongDateTime(updatedAt)}',
                    style:
                        TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
                  ),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _textController,
                autofocus: note == null,
                minLines: 3,
                maxLines: 6,
                maxLength: BloodTestNote.maxLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: BloodTestNoteDialog.textLabel,
                  hintText: BloodTestNoteDialog.textHint,
                  hintMaxLines: 3,
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 4),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.event_available_outlined,
                  color: waitUntil == null
                      ? Colors.grey.shade600
                      : theme.colorScheme.primary,
                ),
                title: const Text(BloodTestNoteDialog.dateLabel),
                subtitle: Text(
                  waitUntil == null
                      ? BloodTestNoteDialog.noDateText
                      : DateFormatter.formatLongDate(waitUntil),
                  style: TextStyle(
                    fontWeight:
                        waitUntil == null ? null : FontWeight.bold,
                  ),
                ),
                trailing: waitUntil == null
                    ? const Icon(Icons.calendar_today)
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        tooltip: BloodTestNoteDialog.clearDateTooltip,
                        onPressed: () => setState(() => _waitUntil = null),
                      ),
                onTap: _pickDate,
              ),
              const SizedBox(height: 4),
              _dateExplanation(),
            ],
          ),
        ),
      ),
      actions: [
        if (note != null)
          TextButton(
            onPressed: _delete,
            style: TextButton.styleFrom(foregroundColor: Colors.red.shade700),
            child: const Text(BloodTestNoteDialog.deleteLabel),
          ),
        TextButton(
          onPressed: () => DialogUtils.closeOwnRoute(context),
          child: const Text(BloodTestNoteDialog.cancelLabel),
        ),
        FilledButton(
          onPressed: _hasContent ? _save : null,
          child: const Text(BloodTestNoteDialog.saveLabel),
        ),
      ],
    );
  }
}
