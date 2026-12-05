// lib/utils/menu_utils.dart
import 'package:flutter/material.dart';

const double _menuScreenMargin = 8;
const double _defaultMenuVerticalPadding = 16;

Future<T?> showMenuAt<T>(
  BuildContext context, {
  required Offset globalPosition,
  Size anchorSize = Size.zero,
  required List<PopupMenuEntry<T>> items,
}) async {
  final RenderObject? overlay = Overlay.of(context).context.findRenderObject();
  if (overlay is! RenderBox) return null;

  final Size screen = overlay.size;
  final Rect anchor = globalPosition & anchorSize;
  final EdgeInsets safeArea = MediaQuery.paddingOf(context);
  final double menuHeight = items.fold<double>(
        0,
        (double sum, PopupMenuEntry<T> item) => sum + item.height,
      ) +
      (PopupMenuTheme.of(context).menuPadding?.vertical ??
          _defaultMenuVerticalPadding);
  final bool fitsBelow = anchor.bottom + menuHeight <=
      screen.height - _menuScreenMargin - safeArea.bottom;
  final bool fitsAbove =
      anchor.top - menuHeight >= _menuScreenMargin + safeArea.top;
  final double top =
      !fitsBelow && fitsAbove ? anchor.top - menuHeight : anchor.bottom;

  return showMenu<T>(
    context: context,
    position: RelativeRect.fromLTRB(
      anchor.left,
      top,
      screen.width - anchor.right,
      screen.height - top,
    ),
    items: items,
  );
}
