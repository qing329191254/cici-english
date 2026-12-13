import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('登录页展示手机号、密码和协议', (tester) async {
    await launchLoggedOutApp(tester);
    expect(find.text('手机号'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
    expect(find.text('轻松学英语 · 像玩游戏一样练起来'), findsOneWidget);
    expect(find.textContaining('用户协议'), findsWidgets);
    expect(find.textContaining('隐私政策'), findsWidgets);
  });

  testWidgets('登录页可切换密码可见，并打开协议页', (tester) async {
    await launchLoggedOutApp(tester);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), demoPassword);
    await tester.tap(find.byIcon(Icons.visibility_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.visibility_off_rounded), findsOneWidget);
    expect(find.text(demoPassword), findsWidgets);

    await tapTextSpan(tester, '《用户协议》');
    await tester.pump(const Duration(milliseconds: 400));
    expectPluginSafePage(tester, '用户协议');
    await goBack(tester);
    await pumpUntilHit(tester, find.text('开始学习'));

    await tapTextSpan(tester, '《隐私政策》');
    await tester.pump(const Duration(milliseconds: 400));
    expectPluginSafePage(tester, '隐私政策');
    await goBack(tester);
    await pumpUntilHit(tester, find.text('开始学习'));
  });

  testWidgets('空表单提交会提示校验', (tester) async {
    await launchLoggedOutApp(tester);
    await tester.tap(find.text('开始学习'));
    await tester.pump();
    expect(find.text('请输入手机号'), findsWidgets);
    expect(find.text('请输入密码'), findsWidgets);
  });

  testWidgets('错误手机号格式不能提交', (tester) async {
    await launchLoggedOutApp(tester);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '123');
    await tester.enterText(fields.at(1), demoPassword);
    await tester.tap(find.text('开始学习'));
    await tester.pump();
    expect(find.text('请输入正确的手机号'), findsOneWidget);
    expect(find.text('学习'), findsNothing);
  });

  testWidgets('错误密码不能进入首页', (tester) async {
    await launchLoggedOutApp(tester);
    await agreeAndLogin(tester, username: studentUser, password: 'wrong-pass');
    await pumpUntil(tester, find.text('手机号或密码错误'));
    expect(find.text('开始学习'), findsOneWidget);
    expect(find.text('学习'), findsNothing);
  });

  testWidgets('未勾选协议时会先弹出确认', (tester) async {
    await launchLoggedOutApp(tester);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), studentUser);
    await tester.enterText(fields.at(1), demoPassword);
    await tester.tap(find.text('开始学习'));
    await pumpUntil(tester, find.textContaining('请阅读并同意'));
    expect(find.text('同意'), findsOneWidget);
    expect(find.text('再想想'), findsOneWidget);
  });

  testWidgets('协议确认点再想想仍留在登录页', (tester) async {
    await launchLoggedOutApp(tester);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), studentUser);
    await tester.enterText(fields.at(1), demoPassword);
    await tester.tap(find.text('开始学习'));
    await pumpUntil(tester, find.text('再想想'));
    await tester.tap(find.text('再想想'));
    await tester.pump();
    expect(find.text('开始学习'), findsOneWidget);
    expect(find.text('学习'), findsNothing);
  });

  testWidgets('协议确认点同意后学生可登录', (tester) async {
    await launchLoggedOutApp(tester);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), studentUser);
    await tester.enterText(fields.at(1), demoPassword);
    await tester.tap(find.text('开始学习'));
    await pumpUntil(tester, find.text('同意'));
    await tester.tap(find.text('同意'));
    await pumpUntilAny(tester, [
      find.text(seedHomeworkTitle),
      find.text(seedHomeworkTitle2),
      find.text('请完成跟读与拼写'),
    ]);
    expect(find.text('学习'), findsWidgets);
  });

  testWidgets('学生账号不能进老师端', (tester) async {
    await loginAsStudent(tester);
    expect(find.text('作业'), findsNothing);
    expect(find.text('点评'), findsNothing);
    expect(find.text('学习'), findsWidgets);
  });

  testWidgets('老师账号可登录并看到老师端页签', (tester) async {
    await loginAsTeacher(tester);
    expect(find.text('作业'), findsWidgets);
    expect(find.text('点评'), findsWidgets);
    expect(find.text('用户'), findsWidgets);
    expect(find.text('学习'), findsNothing);
  });
}
