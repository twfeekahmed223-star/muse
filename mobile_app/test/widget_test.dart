import 'package:flutter_test/flutter_test.dart';
import 'package:muse_community/main.dart';

void main() {
  testWidgets('MuseCommunityApp renders AuthScreen smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const MuseCommunityApp());
    expect(find.text('Muse Community'), findsOneWidget);
  });
}
