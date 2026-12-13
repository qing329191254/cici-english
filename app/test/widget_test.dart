import 'package:cici_english_app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows login page when not logged in', (WidgetTester tester) async {
    await tester.pumpWidget(const CiciEnglishApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('开始学习'), findsOneWidget);
    expect(find.text('手机号'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
  });
}
