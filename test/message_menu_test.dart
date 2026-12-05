import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngy_app/widgets/chat/message_actions_sheet.dart';
import 'package:ngy_app/widgets/reaction_picker.dart';

void main() {
  const Set<TargetPlatform> desktopPlatforms = {
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  };

  test('sağ tık menüsü masaüstünde ve Mac\'teki iOS uygulamasında açılır', () {
    for (final TargetPlatform platform in TargetPlatform.values) {
      for (final bool onMac in <bool>[false, true]) {
        final bool expected = desktopPlatforms.contains(platform) ||
            (platform == TargetPlatform.iOS && onMac);
        expect(
          messageMenuByMouse(platform, iosAppOnMac: onMac),
          expected,
          reason: '$platform, Mac: $onMac',
        );
      }
    }
  });

  group('showMessageMenuAt', () {
    const Offset clickAt = Offset(200, 300);

    Future<BuildContext> pumpPage(WidgetTester tester) async {
      late BuildContext pageContext;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          pageContext = context;
          return const Scaffold();
        }),
      ));
      return pageContext;
    }

    testWidgets('"Yanıtla", "İfade Bırak" ve diğer işlemler sırayla gelir; '
        'seçilen işlem döner', (tester) async {
      final BuildContext context = await pumpPage(tester);
      final Future<MessageActionChoice?> chosen = showMessageMenuAt(
        context,
        globalPosition: clickAt,
        canReact: true,
        actions: const <MessageAction>[
          MessageAction.reply,
          MessageAction.copy,
        ],
      );
      await tester.pumpAndSettle();

      final double replyY = tester.getCenter(find.text('Yanıtla')).dy;
      final double reactY = tester.getCenter(find.text(kMessageReactLabel)).dy;
      final double copyY = tester.getCenter(find.text('Mesajı Kopyala')).dy;
      expect(replyY, lessThan(reactY));
      expect(reactY, lessThan(copyY));

      await tester.tap(find.text('Mesajı Kopyala'));
      await tester.pumpAndSettle();
      final MessageActionChoice? choice = await chosen;
      expect(choice?.action, MessageAction.copy);
      expect(choice?.emoji, isNull);
    });

    testWidgets('"İfade Bırak" ifade seçicisini açar; seçilen ifade döner',
        (tester) async {
      final BuildContext context = await pumpPage(tester);
      final Future<MessageActionChoice?> chosen = showMessageMenuAt(
        context,
        globalPosition: clickAt,
        canReact: true,
        actions: const <MessageAction>[MessageAction.reply],
        currentEmoji: '👍',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(kMessageReactLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text('❤️'));
      await tester.pumpAndSettle();

      final MessageActionChoice? choice = await chosen;
      expect(choice?.emoji, '❤️');
      expect(choice?.action, isNull);
    });

    testWidgets('alan verilince menü alanın altından, ekranın boş tarafına '
        'açılır; ifade seçicisi alanın ortasında açılır', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final BuildContext context = await pumpPage(tester);
      final Finder reply = find.widgetWithText(PopupMenuItem<Object>, 'Yanıtla');

      Future<MessageActionChoice?> openBelow(Rect anchor) => showMessageMenuAt(
            context,
            globalPosition: anchor.topLeft,
            anchorSize: anchor.size,
            canReact: true,
            actions: const <MessageAction>[MessageAction.reply],
          );

      Future<void> dismiss() async {
        await tester.tapAt(const Offset(5, 590));
        await tester.pumpAndSettle();
      }

      const Rect nearLeft = Rect.fromLTWH(100, 120, 36, 0);
      final Future<MessageActionChoice?> left = openBelow(nearLeft);
      await tester.pumpAndSettle();
      expect(tester.getRect(reply).left, moreOrLessEquals(nearLeft.left));
      expect(tester.getRect(reply).top, greaterThanOrEqualTo(nearLeft.bottom));
      await dismiss();
      expect(await left, isNull);

      const Rect nearRight = Rect.fromLTWH(700, 120, 36, 0);
      final Future<MessageActionChoice?> right = openBelow(nearRight);
      await tester.pumpAndSettle();
      expect(tester.getRect(reply).right, moreOrLessEquals(nearRight.right));
      expect(tester.getRect(reply).top, greaterThanOrEqualTo(nearRight.bottom));
      await dismiss();
      expect(await right, isNull);

      Future<Rect> pickerRectFor(Rect anchor) async {
        final Future<MessageActionChoice?> picked = openBelow(anchor);
        await tester.pumpAndSettle();
        await tester.tap(find.text(kMessageReactLabel));
        await tester.pumpAndSettle();
        final Rect picker = tester.getRect(find.byType(QuickReactionRow));
        await tester.tap(find.text('👍'));
        await tester.pumpAndSettle();
        expect((await picked)?.emoji, '👍');
        return picker;
      }

      const Rect middle = Rect.fromLTWH(380, 300, 36, 0);
      final Rect underArrow = await pickerRectFor(middle);
      final Rect atCenter = await pickerRectFor(middle.center & Size.zero);
      expect(underArrow, atCenter);
      expect(underArrow.bottom, lessThan(middle.top));
    });

    testWidgets('altta yer yoksa menü alanın ya da tıklanan noktanın üstünden '
        'açılır', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final BuildContext context = await pumpPage(tester);
      final Finder reply = find.widgetWithText(PopupMenuItem<Object>, 'Yanıtla');
      final Finder react =
          find.widgetWithText(PopupMenuItem<Object>, kMessageReactLabel);

      for (final Rect anchor in const <Rect>[
        Rect.fromLTWH(100, 540, 36, 36),
        Rect.fromLTWH(300, 560, 0, 0),
      ]) {
        final Future<MessageActionChoice?> chosen = showMessageMenuAt(
          context,
          globalPosition: anchor.topLeft,
          anchorSize: anchor.size,
          canReact: true,
          actions: const <MessageAction>[MessageAction.reply],
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(reply).top, lessThan(anchor.top),
            reason: '$anchor');
        expect(tester.getRect(react).bottom, lessThanOrEqualTo(anchor.top),
            reason: '$anchor');
        expect(tester.getRect(react).bottom, greaterThan(anchor.top - 16),
            reason: '$anchor');
        expect(tester.getRect(reply).left, moreOrLessEquals(anchor.left),
            reason: '$anchor');

        await tester.tapAt(const Offset(790, 5));
        await tester.pumpAndSettle();
        expect(await chosen, isNull);
      }
    });

    testWidgets('kendi mesajında "İfade Bırak" yok; kapatılırsa null döner',
        (tester) async {
      final BuildContext context = await pumpPage(tester);
      final Future<MessageActionChoice?> chosen = showMessageMenuAt(
        context,
        globalPosition: clickAt,
        canReact: false,
        actions: const <MessageAction>[MessageAction.reply],
      );
      await tester.pumpAndSettle();

      expect(find.text('Yanıtla'), findsOneWidget);
      expect(find.text(kMessageReactLabel), findsNothing);

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(await chosen, isNull);
    });
  });
}
