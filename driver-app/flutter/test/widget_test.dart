import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baqala_team/main.dart';

void main() {
  // A phone-sized screen (390 x 844), so the tests see the layout of a phone.
  // Buttons are found by the name a screen reader announces, so that is
  // checked too. The returned handle has to be disposed at the end of a test.
  SemanticsHandle usePhoneScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    // The font used in tests is about twice as wide as the real fonts. Scaling
    // text down keeps line lengths close to what a phone shows.
    tester.platformDispatcher.textScaleFactorTestValue = 0.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    return tester.ensureSemantics();
  }

  Future<void> logIn(WidgetTester tester) async {
    await tester.pumpWidget(const TeamApp());
    expect(find.text('Log in'), findsOneWidget);
    await tester.tap(find.text('Log In'));
    await tester.pump();
    expect(find.text('Hello, Rashid'), findsOneWidget);
  }

  Future<void> openScreen(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('log in, confirm a new order and pack it', (WidgetTester tester) async {
    final semantics = usePhoneScreen(tester);
    await logIn(tester);

    await openScreen(tester, find.text('#BQ-2051'));
    expect(find.text('Confirm Order'), findsOneWidget);

    await tester.tap(find.text('Confirm Order'));
    await tester.pump();
    expect(find.text('Order confirmed'), findsOneWidget);
    expect(find.text('· 0 of 4 products done'), findsOneWidget);

    // Four products: tick each one, then the order can be marked as packed.
    for (final name in ['Fresh Milk packed', 'Free-Range Eggs packed', 'Farmhouse Loaf packed', 'Orange Juice packed']) {
      await tester.tap(find.bySemanticsLabel(name));
      await tester.pump();
    }
    expect(find.text('· 4 of 4 products done'), findsOneWidget);

    await tester.tap(find.text('Packed, Ready to Go'));
    await tester.pump();
    expect(find.text('Start Delivery'), findsOneWidget);

    // Let the confirmation at the top disappear before the test ends.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Marked as packed'), findsNothing);
    semantics.dispose();
  });

  testWidgets('drive, hand over and finish the delivery', (WidgetTester tester) async {
    final semantics = usePhoneScreen(tester);
    await logIn(tester);

    // The order that is already on the way is reachable from the banner.
    await openScreen(tester, find.textContaining('Sharing live location'));
    expect(find.text('I’ve Arrived'), findsOneWidget);

    await tester.tap(find.text('I’ve Arrived'));
    await tester.pump();
    expect(find.text('How did the handover go?'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Left at the door'));
    await tester.pump();
    await tester.tap(find.text('Complete Delivery'));
    await tester.pump();
    expect(find.text('Delivered just now'), findsOneWidget);
    expect(find.text('Anything to report?'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    semantics.dispose();
  });

  testWidgets('a message in the store chat gets an answer', (WidgetTester tester) async {
    final semantics = usePhoneScreen(tester);
    await logIn(tester);

    await tester.tap(find.text('Chats').last);
    await tester.pump();
    await openScreen(tester, find.text('Aisha · Store Manager'));

    await tester.enterText(find.byType(EditableText), 'On my way back');
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pump();
    expect(find.text('On my way back'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Got it, thanks.'), findsOneWidget);
    semantics.dispose();
  });
}
