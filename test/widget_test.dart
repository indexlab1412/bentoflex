import 'package:flutter_test/flutter_test.dart';
import 'package:ocd_perfectionist/main.dart';

void main() {
  testWidgets('App launches correctly and renders BentoFlex hub', (WidgetTester tester) async {
    await tester.pumpWidget(const BentoFlexApp());
    await tester.pumpAndSettle();
    expect(find.text('BENTOFLEX'), findsOneWidget);
    expect(find.text('Bento Stretch Arcade'), findsOneWidget);
    expect(find.text('Sushi Spin & Swap'), findsWidgets);
    expect(find.text('PLAY SUSHI SWAP'), findsOneWidget);
  });
}
