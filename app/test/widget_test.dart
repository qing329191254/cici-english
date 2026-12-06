import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cici_english_app/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows login page when not logged in', (WidgetTester tester) async {
    await tester.pumpWidget(const CiciEnglishApp());
    await tester.pumpAndSettle();
    expect(find.text('开始学习'), findsOneWidget);
    expect(find.text('账号'), findsOneWidget);
  });
}
