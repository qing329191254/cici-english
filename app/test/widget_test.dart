import 'package:cici_english_app/main.dart';
import 'package:flutter/material.dart';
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

  testWidgets('login field long-press menu is Chinese', (WidgetTester tester) async {
    await tester.pumpWidget(const CiciEnglishApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final fieldContext = tester.element(find.byType(TextFormField).first);
    final labels = MaterialLocalizations.of(fieldContext);
    expect(labels.pasteButtonLabel, '粘贴');
    expect(labels.copyButtonLabel, '复制');
    expect(labels.cutButtonLabel, '剪切');
    expect(labels.selectAllButtonLabel, '全选');
  });
}
