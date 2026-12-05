// lib/widgets/chat/message_menu_arrow.dart
import 'package:flutter/gestures.dart'
    show PointerEnterEvent, PointerExitEvent;
import 'package:flutter/material.dart';

const String kMessageMenuLabel = 'Menü';

const Color _mediaShade = Color(0x80000000);

class MessageMenuArrow extends StatefulWidget {
  final Widget child;
  final Color background;
  final Color iconColor;
  final double cornerRadius;
  final Future<void> Function(Rect anchor) onOpen;
  final bool _onMedia;

  const MessageMenuArrow({
    super.key,
    required this.background,
    required this.iconColor,
    required this.cornerRadius,
    required this.onOpen,
    required this.child,
  }) : _onMedia = false;

  const MessageMenuArrow.onMedia({
    super.key,
    required this.cornerRadius,
    required this.onOpen,
    required this.child,
  })  : background = _mediaShade,
        iconColor = Colors.white,
        _onMedia = true;

  @override
  State<MessageMenuArrow> createState() => _MessageMenuArrowState();
}

class _MessageMenuArrowState extends State<MessageMenuArrow> {
  static const double _boxSize = 36;
  static const double _iconSize = 22;
  static const EdgeInsets _iconPadding = EdgeInsets.only(top: 2, right: 4);
  static const List<double> _bubbleShadeStops = <double>[0, 0.7, 1];
  static const List<double> _mediaShadeStops = <double>[0, 0.3, 1];
  static const List<Shadow> _mediaIconShadows = <Shadow>[
    Shadow(color: Color(0x8A000000), blurRadius: 3),
  ];
  static const Duration _fadeDuration = Duration(milliseconds: 120);

  // Mac'teki iOS uygulamasında üzerine gelme ve her tıklama ayrı aygıttan
  // gelir; tıklayan aygıtın çıkışı oku gizlemesin.
  final Set<int> _hoveringDevices = <int>{};
  bool _menuOpen = false;
  bool _arrowInTree = false;

  bool get _visible => _menuOpen || _hoveringDevices.isNotEmpty;

  void _update(VoidCallback change) {
    if (!mounted) return;
    setState(() {
      change();
      if (_visible) _arrowInTree = true;
    });
  }

  void _onEnter(PointerEnterEvent event) =>
      _update(() => _hoveringDevices.add(event.device));

  void _onExit(PointerExitEvent event) =>
      _update(() => _hoveringDevices.remove(event.device));

  void _onFadeEnd() {
    if (!mounted || _visible) return;
    setState(() => _arrowInTree = false);
  }

  Future<void> _open(BuildContext arrowContext) async {
    if (_menuOpen) return;
    final RenderObject? box = arrowContext.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final Offset topLeft = box.localToGlobal(Offset.zero);

    _update(() => _menuOpen = true);
    try {
      await widget.onOpen(topLeft & box.size);
    } finally {
      _update(() => _menuOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      opaque: false,
      onEnter: _onEnter,
      onExit: _onExit,
      child: Stack(
        children: [
          widget.child,
          Positioned(
            top: 0,
            right: 0,
            child: AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: _fadeDuration,
              onEnd: _onFadeEnd,
              child: _arrowInTree ? _buildArrow() : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArrow() {
    final bool onMedia = widget._onMedia;
    final Color shade = widget.background;
    return Semantics(
      button: true,
      label: kMessageMenuLabel,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Builder(
          builder: (arrowContext) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _open(arrowContext),
            child: Container(
              width: _boxSize,
              height: _boxSize,
              alignment: Alignment.topRight,
              padding: _iconPadding,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.only(
                  topRight: Radius.circular(widget.cornerRadius),
                ),
                gradient: RadialGradient(
                  center: Alignment.topRight,
                  radius: 1,
                  colors: <Color>[shade, shade, shade.withValues(alpha: 0)],
                  stops: onMedia ? _mediaShadeStops : _bubbleShadeStops,
                ),
              ),
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: _iconSize,
                color: widget.iconColor,
                shadows: onMedia ? _mediaIconShadows : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
