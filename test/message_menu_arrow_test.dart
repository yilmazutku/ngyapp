import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngy_app/widgets/chat/message_menu_arrow.dart';

const Key _bubbleKey = ValueKey<String>('bubble');
const Offset _bubbleOrigin = Offset(100, 100);
const Size _bubbleSize = Size(220, 90);
const Offset _outside = Offset(20, 20);
const Color _bubbleColor = Color(0xFFE0E0E0);
const Color _iconColor = Color(0x8A000000);
const double _radius = 12;

void main() {
  final Finder arrow = find.byWidgetPredicate((widget) =>
      widget is Semantics && widget.properties.label == kMessageMenuLabel);
  final Finder bubble = find.byKey(_bubbleKey);

  late List<Rect> opened;
  late Completer<void> menu;
  late int bubbleTaps;
  late List<TestGesture> liveMice;
  int nextDevice = 10;

  Future<void> pumpArrow(
    WidgetTester tester, {
    bool onMedia = false,
    bool shown = true,
  }) async {
    Future<void> onOpen(Rect anchor) {
      opened.add(anchor);
      return menu.future;
    }

    final Widget child = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => bubbleTaps++,
      child: SizedBox.fromSize(key: _bubbleKey, size: _bubbleSize),
    );
    final Widget wrapped = onMedia
        ? MessageMenuArrow.onMedia(
            cornerRadius: _radius,
            onOpen: onOpen,
            child: child,
          )
        : MessageMenuArrow(
            background: _bubbleColor,
            iconColor: _iconColor,
            cornerRadius: _radius,
            onOpen: onOpen,
            child: child,
          );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            Positioned(
              left: _bubbleOrigin.dx,
              top: _bubbleOrigin.dy,
              child: shown ? wrapped : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  void reset(WidgetTester tester) {
    opened = <Rect>[];
    menu = Completer<void>();
    bubbleTaps = 0;
    liveMice = <TestGesture>[];
    addTearDown(() async {
      for (final TestGesture mouse in liveMice) {
        await mouse.removePointer();
      }
    });
  }

  Future<TestGesture> addMouse(WidgetTester tester, Offset at) async {
    final int device = nextDevice++;
    final TestGesture mouse = TestGesture(
      dispatcher: tester.sendEventToBinding,
      kind: PointerDeviceKind.mouse,
      device: device,
      pointer: device,
    );
    await mouse.addPointer(location: at);
    liveMice.add(mouse);
    await tester.pumpAndSettle();
    return mouse;
  }

  Future<void> removeMouse(WidgetTester tester, TestGesture mouse) async {
    await mouse.removePointer();
    liveMice.remove(mouse);
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester tester, TestGesture mouse, Offset at) async {
    await mouse.moveTo(at);
    await mouse.down(at);
    await mouse.up();
    await tester.pumpAndSettle();
  }

  Future<void> clickWithOwnDevice(WidgetTester tester, Offset at) async {
    final TestGesture click = await addMouse(tester, at);
    await click.down(at);
    await click.up();
    await removeMouse(tester, click);
  }

  testWidgets('fare gelmeden ok yok; gelince sağ üst köşede belirir, çıkınca '
      'kaybolur', (tester) async {
    reset(tester);
    await pumpArrow(tester);
    expect(arrow, findsNothing);

    final TestGesture mouse = await addMouse(tester, _outside);
    expect(arrow, findsNothing);

    await mouse.moveTo(tester.getCenter(bubble));
    await tester.pumpAndSettle();
    expect(arrow, findsOneWidget);
    final Rect box = tester.getRect(arrow);
    expect(box.topRight, tester.getRect(bubble).topRight);
    expect(box.width, box.height);
    expect(tester.getRect(bubble).contains(box.center), isTrue);

    await mouse.moveTo(tester.getBottomLeft(bubble) + const Offset(2, -2));
    await tester.pumpAndSettle();
    expect(arrow, findsOneWidget);

    await mouse.moveTo(_outside);
    await tester.pumpAndSettle();
    expect(arrow, findsNothing);
    expect(opened, isEmpty);
  });

  testWidgets('ok kaybolurken solar; solarken fare dönerse ok kalır',
      (tester) async {
    reset(tester);
    await pumpArrow(tester);
    final TestGesture mouse = await addMouse(tester, tester.getCenter(bubble));
    double opacity() => tester
        .widget<FadeTransition>(find
            .ancestor(of: arrow, matching: find.byType(FadeTransition))
            .first)
        .opacity
        .value;
    expect(opacity(), 1);

    await mouse.moveTo(_outside);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(arrow, findsOneWidget);
    final double faded = opacity();
    expect(faded, inExclusiveRange(0, 1));

    await mouse.moveTo(tester.getCenter(bubble));
    await tester.pump();
    expect(opacity(), moreOrLessEquals(faded));
    await tester.pump(const Duration(milliseconds: 16));
    expect(opacity(), greaterThan(faded));
    await tester.pumpAndSettle();
    expect(arrow, findsOneWidget);
    expect(opacity(), 1);

    await mouse.moveTo(_outside);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    expect(arrow, findsNothing);
  });

  testWidgets('fare pencereden çıkınca (aygıt kalkınca) ok kaybolur',
      (tester) async {
    reset(tester);
    await pumpArrow(tester);
    final TestGesture mouse = await addMouse(tester, tester.getCenter(bubble));
    expect(arrow, findsOneWidget);

    await removeMouse(tester, mouse);
    expect(arrow, findsNothing);
  });

  testWidgets('üzerinde iki aygıt varken biri çıkınca ok kalır, ikisi de '
      'çıkınca kaybolur', (tester) async {
    reset(tester);
    await pumpArrow(tester);
    final Offset center = tester.getCenter(bubble);
    final TestGesture hover = await addMouse(tester, center);
    final TestGesture other = await addMouse(tester, center);
    expect(arrow, findsOneWidget);

    await removeMouse(tester, other);
    expect(arrow, findsOneWidget);

    await clickWithOwnDevice(tester, center);
    expect(arrow, findsOneWidget);
    expect(bubbleTaps, 1);
    expect(opened, isEmpty);

    await hover.moveTo(_outside);
    await tester.pumpAndSettle();
    expect(arrow, findsNothing);
  });

  testWidgets('dokunmatikte ok çıkmaz', (tester) async {
    reset(tester);
    await pumpArrow(tester);

    await tester.tap(bubble);
    await tester.pumpAndSettle();
    expect(arrow, findsNothing);
    expect(bubbleTaps, 1);

    final TestGesture press =
        await tester.startGesture(tester.getCenter(bubble));
    await tester.pump(kLongPressTimeout);
    expect(arrow, findsNothing);
    await press.up();
    await tester.pumpAndSettle();
    expect(arrow, findsNothing);
  });

  testWidgets('oka tıklanınca onOpen okun ekrandaki yeriyle bir kez çağrılır; '
      'tıklama baloncuğa geçmez', (tester) async {
    reset(tester);
    await pumpArrow(tester);
    final TestGesture mouse = await addMouse(tester, tester.getCenter(bubble));
    final Rect box = tester.getRect(arrow);

    await click(tester, mouse, box.center);
    expect(opened, <Rect>[box]);
    expect(bubbleTaps, 0);

    await tester.tap(arrow);
    await tester.pumpAndSettle();
    expect(opened, hasLength(1));
    expect(bubbleTaps, 0);

    menu.complete();
    await tester.pumpAndSettle();
    expect(arrow, findsOneWidget);

    menu = Completer<void>();
    await click(tester, mouse, box.center);
    expect(opened, <Rect>[box, box]);
    menu.complete();
    await tester.pumpAndSettle();

    await click(tester, mouse, tester.getTopLeft(bubble) + const Offset(5, 5));
    expect(bubbleTaps, 1);
    expect(opened, hasLength(2));
  });

  testWidgets('menü açıkken fare çıksa da ok kalır; menü kapanınca kaybolur',
      (tester) async {
    reset(tester);
    await pumpArrow(tester);
    final TestGesture mouse = await addMouse(tester, tester.getCenter(bubble));
    await click(tester, mouse, tester.getCenter(arrow));
    expect(opened, hasLength(1));

    await mouse.moveTo(_outside);
    await tester.pumpAndSettle();
    expect(arrow, findsOneWidget);

    menu.complete();
    await tester.pumpAndSettle();
    expect(arrow, findsNothing);
  });

  testWidgets('Mac: üzerine gelme aygıtı tıklarken kalkıp yeniden gelse de '
      'tıklama oku açar', (tester) async {
    reset(tester);
    await pumpArrow(tester);
    final TestGesture hover =
        await addMouse(tester, tester.getCenter(bubble));
    final Offset arrowCenter = tester.getCenter(arrow);
    await hover.moveTo(arrowCenter);
    await tester.pumpAndSettle();

    await hover.removePointer();
    liveMice.remove(hover);
    await tester.pump(const Duration(milliseconds: 16));
    final TestGesture click = TestGesture(
      dispatcher: tester.sendEventToBinding,
      kind: PointerDeviceKind.mouse,
      device: nextDevice,
      pointer: nextDevice++,
    );
    await click.addPointer(location: arrowCenter);
    await tester.pump();
    expect(
      tester
          .widget<FadeTransition>(find
              .ancestor(of: arrow, matching: find.byType(FadeTransition))
              .first)
          .opacity
          .value,
      greaterThan(0.5),
    );
    await click.down(arrowCenter);
    await tester.pump(const Duration(milliseconds: 80));
    await click.up();
    await click.removePointer();
    await addMouse(tester, arrowCenter);

    expect(opened, hasLength(1));
    expect(bubbleTaps, 0);
    menu.complete();
    await tester.pumpAndSettle();
    expect(arrow, findsOneWidget);
  });

  testWidgets('menü açıkken mesaj kaldırılırsa hata olmaz', (tester) async {
    reset(tester);
    await pumpArrow(tester);
    final TestGesture mouse = await addMouse(tester, tester.getCenter(bubble));
    await click(tester, mouse, tester.getCenter(arrow));
    expect(opened, hasLength(1));

    await pumpArrow(tester, shown: false);
    expect(arrow, findsNothing);
    menu.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await mouse.moveTo(_outside);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('imleç okun üstünde el işareti olur', (tester) async {
    reset(tester);
    await pumpArrow(tester);
    final TestGesture mouse = await addMouse(tester, tester.getCenter(bubble));
    final int device = nextDevice - 1;
    final MouseTracker tracker = RendererBinding.instance.mouseTracker;
    expect(tracker.debugDeviceActiveCursor(device), SystemMouseCursors.basic);

    await mouse.moveTo(tester.getCenter(arrow));
    await tester.pumpAndSettle();
    expect(tracker.debugDeviceActiveCursor(device), SystemMouseCursors.click);
  });

  testWidgets('ekran okuyucuya "Menü" düğmesi olarak görünür ve onunla açılır',
      (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    reset(tester);
    await pumpArrow(tester);
    await addMouse(tester, tester.getCenter(bubble));

    expect(
      tester.getSemantics(arrow),
      isSemantics(
        label: kMessageMenuLabel,
        isButton: true,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel(kMessageMenuLabel));
    await tester.pumpAndSettle();
    expect(opened, hasLength(1));
    semantics.dispose();
  });

  testWidgets('baloncukta ok baloncuk renginde geçişin üstünde; köşe '
      'yuvarlaklığı baloncuğunki', (tester) async {
    reset(tester);
    await pumpArrow(tester);
    await addMouse(tester, tester.getCenter(bubble));

    final Icon icon = tester.widget<Icon>(
        find.descendant(of: arrow, matching: find.byType(Icon)));
    expect(icon.icon, Icons.keyboard_arrow_down_rounded);
    expect(icon.color, _iconColor);
    expect(icon.shadows, isNull);

    final BoxDecoration decoration = tester
        .widget<Container>(
            find.descendant(of: arrow, matching: find.byType(Container)))
        .decoration! as BoxDecoration;
    final RadialGradient shade = decoration.gradient! as RadialGradient;
    expect(shade.center, Alignment.topRight);
    expect(shade.colors.first, _bubbleColor);
    expect(shade.colors.last.a, 0);
    expect(decoration.borderRadius,
        const BorderRadius.only(topRight: Radius.circular(_radius)));
  });

  testWidgets('fotoğrafta ok beyaz ve gölgeli, koyu geçişin üstünde',
      (tester) async {
    reset(tester);
    await pumpArrow(tester, onMedia: true);
    await addMouse(tester, tester.getCenter(bubble));

    final Icon icon = tester.widget<Icon>(
        find.descendant(of: arrow, matching: find.byType(Icon)));
    expect(icon.color, Colors.white);
    expect(icon.shadows, isNotEmpty);

    final BoxDecoration decoration = tester
        .widget<Container>(
            find.descendant(of: arrow, matching: find.byType(Container)))
        .decoration! as BoxDecoration;
    final RadialGradient shade = decoration.gradient! as RadialGradient;
    expect(shade.colors.first.r, 0);
    expect(shade.colors.first.a, greaterThan(0.3));
    expect(shade.colors.last.a, 0);
  });
}
