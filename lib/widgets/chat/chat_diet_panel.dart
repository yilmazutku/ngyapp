import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/diet_model.dart';
import '../../models/special_line_model.dart';
import '../../providers/diet_provider.dart';
import '../../providers/special_lines_provider.dart';
import '../../utils/date_formatter.dart';
import '../../utils/diet_menu_parser.dart';
import '../../utils/pdf_launcher.dart';
import '../diet_plan_view.dart';
import '../status_note.dart';

class ChatDietPanel extends StatefulWidget {
  const ChatDietPanel({super.key, required this.userId, this.onClose});

  static const String title = 'Diyet';
  static const String closeTooltip = 'Diyeti kapat';
  static const String loadingText = 'Diyet yükleniyor...';
  static const String emptyText = 'Bu danışana henüz diyet yüklenmemiş.';
  static const String errorText = 'Diyet yüklenemedi.';
  static const String retryLabel = 'Tekrar dene';

  final String userId;
  final VoidCallback? onClose;

  @override
  State<ChatDietPanel> createState() => _ChatDietPanelState();
}

class _ChatDietPanelState extends State<ChatDietPanel> {
  static const String _uploadedLabel = 'Yüklenme';
  static const Color _accent = Colors.deepPurple;

  late final DietProvider _diets =
      Provider.of<DietProvider>(context, listen: false);
  final ScrollController _scrollController = ScrollController();

  StreamSubscription<DietDocument?>? _subscription;
  DietDocument? _diet;
  PageStorageBucket _planStorage = PageStorageBucket();
  bool _loaded = false;
  bool _failed = false;
  bool _specialLinesReady = false;

  @override
  void initState() {
    super.initState();
    final SpecialLinesProvider specialLines =
        Provider.of<SpecialLinesProvider>(context, listen: false);
    _specialLinesReady = specialLines.hasLoaded;
    if (!_specialLinesReady) _loadSpecialLines(specialLines);
    _listen();
  }

  @override
  void didUpdateWidget(ChatDietPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) _listen();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadSpecialLines(SpecialLinesProvider specialLines) async {
    await specialLines
        .fetchSpecialLines()
        .catchError((Object e) => SpecialLinesRegistry.custom);
    if (mounted) setState(() => _specialLinesReady = true);
  }

  void _show(DietDocument? diet) {
    if (diet?.docId != _diet?.docId) _planStorage = PageStorageBucket();
    _diet = diet;
  }

  void _listen() {
    _subscription?.cancel();
    _loaded = _diets.hasLatestDiet(widget.userId);
    _show(_diets.latestDietOf(widget.userId));
    _failed = false;
    _subscription = _diets.watchLatestDiet(widget.userId).listen(
      (DietDocument? diet) {
        if (!mounted) return;
        setState(() {
          _show(diet);
          _loaded = true;
          _failed = false;
        });
      },
      onError: (Object e) {
        if (!mounted) return;
        setState(() => _failed = true);
      },
    );
  }

  void _retry() => setState(_listen);

  @override
  Widget build(BuildContext context) {
    final DietDocument? diet = _diet;
    return Material(
      color: Colors.grey.shade50,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(_loaded ? diet : null),
          Expanded(child: _buildBody(diet)),
        ],
      ),
    );
  }

  Widget _buildHeader(DietDocument? diet) {
    final DateTime? uploadTime = diet?.uploadTime;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.07),
        border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
      ),
      child: Row(
        children: [
          const Icon(Icons.restaurant_menu_rounded, color: _accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  ChatDietPanel.title,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                if (diet != null)
                  Text(
                    diet.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade800,
                    ),
                  ),
                if (uploadTime != null)
                  Text(
                    '$_uploadedLabel: '
                    '${DateFormatter.formatLongDateTime(uploadTime)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
              ],
            ),
          ),
          if (widget.onClose != null)
            IconButton(
              tooltip: ChatDietPanel.closeTooltip,
              icon: const Icon(Icons.close_rounded),
              onPressed: widget.onClose,
            ),
        ],
      ),
    );
  }

  Widget _buildBody(DietDocument? diet) {
    if (!_loaded) {
      if (_failed) {
        return StatusNote(
          icon: Icons.cloud_off_rounded,
          text: ChatDietPanel.errorText,
          isError: true,
          action: OutlinedButton.icon(
            onPressed: _retry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text(ChatDietPanel.retryLabel),
          ),
        );
      }
      return const StatusNote(
        showProgress: true,
        text: ChatDietPanel.loadingText,
      );
    }
    if (diet == null) {
      return const StatusNote(
        icon: Icons.no_food_outlined,
        text: ChatDietPanel.emptyText,
      );
    }
    if (!_specialLinesReady) {
      return const StatusNote(
        showProgress: true,
        text: ChatDietPanel.loadingText,
      );
    }
    return PageStorage(
      key: ValueKey<String>(diet.docId),
      bucket: _planStorage,
      child: Scrollbar(
        controller: _scrollController,
        child: ListView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            DietPlanView(
              weekday: DietMenu.fromSubtitles(diet.subtitles),
              weekend: DietMenu.fromSubtitles(diet.weekendSubtitles),
              goals: diet.goals,
              onRecipeLink: openRecipeLinks(
                context,
                fallback: diet.legacyRecipe,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
