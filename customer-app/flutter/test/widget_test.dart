import 'package:flutter_test/flutter_test.dart';

import 'package:baqala/main.dart';

void main() {
  testWidgets('the app starts on the welcome screen', (WidgetTester tester) async {
    await tester.pumpWidget(const BaqalaApp());
    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Not Now'), findsOneWidget);
  });
}
