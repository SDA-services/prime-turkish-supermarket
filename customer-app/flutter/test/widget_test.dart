import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baqala/main.dart';
import 'package:baqala/theme.dart';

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

  // Taps something that opens another screen and waits for the slide-in.
  Future<void> openScreen(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('the app starts on the welcome screen', (WidgetTester tester) async {
    final semantics = usePhoneScreen(tester);
    await tester.pumpWidget(const BaqalaApp());
    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Not Now'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('browse, add to cart, check out and follow the order', (WidgetTester tester) async {
    final semantics = usePhoneScreen(tester);
    await tester.pumpWidget(const BaqalaApp());

    await openScreen(tester, find.text('Not Now'));
    expect(find.text('Categories'), findsOneWidget);

    await openScreen(tester, find.bySemanticsLabel('Fruits & Vegetables, from AED 3.95'));
    expect(find.textContaining('here in 30–45 min'), findsOneWidget);

    // The cart starts with three sample products (bananas, apples, avocados).
    await tester.tap(find.bySemanticsLabel('Add Strawberries to cart'));
    await tester.pump();
    expect(find.text('View Cart · 4 items'), findsOneWidget);

    await openScreen(tester, find.text('View Cart · 4 items'));
    expect(find.text('Checkout'), findsOneWidget);
    // 5.25 + 7.50 + 9.00 + 11.50 = AED 33.25, above the free-delivery limit of AED 30.
    expect(find.text('AED 33.25'), findsWidgets);

    await openScreen(tester, find.text('Checkout'));
    expect(find.text('Confirm Address'), findsOneWidget);

    await openScreen(tester, find.text('Confirm Address'));
    expect(find.text('Pay With'), findsOneWidget);

    // The pay button is the main button of the payment screen.
    await openScreen(tester, find.byType(PrimaryButton).last);
    expect(find.text('Order Tracking'), findsOneWidget);
    semantics.dispose();
  });
}
