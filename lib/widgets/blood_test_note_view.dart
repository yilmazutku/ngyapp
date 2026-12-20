import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../dialogs/blood_test_note_dialog.dart';
import '../models/blood_test_note.dart';
import '../providers/blood_test_provider.dart';
import '../utils/date_formatter.dart';
import 'labeled_action_button.dart';

class BloodTestNoteView extends StatelessWidget {
  const BloodTestNoteView({
    super.key,
    required this.note,
    this.maxLines,
    this.onTap,
  });

  static const Color paperColor = Color(0xFFFFF8E1);
  static const String waitingLabel = 'Verilen tarih';
  static const String passedLabel = 'Verilen tarih geçti';
  static const String waitingSuffix = ' · o güne kadar hatırlatma yok';
  static const String passedSuffix = ' · hatırlatmalar yeniden başladı';

  final BloodTestNote note;
  final int? maxLines;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final DateTime? waitUntil = note.waitUntil;
    final bool pausing = note.pausesRemindersOn(DateTime.now());
    final Color dateColor =
        pausing ? Colors.deepPurple : Colors.orange.shade800;
    final String dateText = waitUntil == null
        ? ''
        : '${pausing ? waitingLabel : passedLabel}: '
            '${DateFormatter.formatNumericDate(waitUntil)}';
    final int? maxLines = this.maxLines;
    return Material(
      color: paperColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Colors.amber.shade200),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (note.text.isNotEmpty)
                Text(
                  note.text,
                  maxLines: maxLines,
                  overflow: maxLines == null ? null : TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, height: 1.3),
                ),
              if (waitUntil != null) ...[
                if (note.text.isNotEmpty) const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      pausing
                          ? Icons.notifications_paused_outlined
                          : Icons.notifications_active_outlined,
                      size: 15,
                      color: dateColor,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: dateText,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(
                              text: pausing ? waitingSuffix : passedSuffix,
                            ),
                          ],
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          color: dateColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class BloodTestNoteSection extends StatefulWidget {
  const BloodTestNoteSection({
    super.key,
    required this.userId,
    required this.customerName,
  });

  static const String title = 'Kan tahlili notu';
  static const String addLabel = 'Not ekle';
  static const String editLabel = 'Düzenle';
  static const String retryLabel = 'Yenile';
  static const String loadError = 'Not okunamadı.';

  final String userId;
  final String customerName;

  @override
  State<BloodTestNoteSection> createState() => _BloodTestNoteSectionState();
}

class _BloodTestNoteSectionState extends State<BloodTestNoteSection> {
  late final BloodTestProvider _bloodTests =
      Provider.of<BloodTestProvider>(context, listen: false);
  bool _loaded = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await _bloodTests.fetchNote(widget.userId);
      if (mounted) {
        setState(() {
          _loaded = true;
          _failed = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loaded = true;
          _failed = true;
        });
      }
    }
  }

  void _retry() {
    setState(() {
      _loaded = false;
      _failed = false;
    });
    _load();
  }

  Future<void> _edit() => editBloodTestNote(
        context,
        userId: widget.userId,
        customerName: widget.customerName,
      );

  Widget _action(BloodTestNote? note) {
    if (!_loaded && note == null) {
      return const Padding(
        padding: EdgeInsets.all(6),
        child: SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_failed && note == null) {
      return LabeledActionButton(
        icon: Icons.refresh_rounded,
        label: BloodTestNoteSection.retryLabel,
        dense: true,
        onPressed: _retry,
      );
    }
    return LabeledActionButton(
      icon: note == null ? Icons.note_add_outlined : Icons.edit_note_rounded,
      label: note == null
          ? BloodTestNoteSection.addLabel
          : BloodTestNoteSection.editLabel,
      dense: true,
      onPressed: _edit,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _bloodTests,
      builder: (context, _) {
        final BloodTestNote? note = _bloodTests.noteOf(widget.userId);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(height: 20),
            Row(
              children: [
                Icon(Icons.sticky_note_2_outlined,
                    size: 18, color: Colors.amber.shade800),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    BloodTestNoteSection.title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _action(note),
              ],
            ),
            if (_failed && note == null)
              Text(
                BloodTestNoteSection.loadError,
                style: TextStyle(fontSize: 12.5, color: Colors.red.shade700),
              ),
            if (note != null) ...[
              const SizedBox(height: 6),
              BloodTestNoteView(note: note, onTap: _edit),
            ],
          ],
        );
      },
    );
  }
}
