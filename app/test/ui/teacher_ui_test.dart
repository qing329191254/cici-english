import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('老师登录后作业页展示种子作业', (tester) async {
    await loginAsTeacher(tester);
    expect(find.text('作业'), findsWidgets);
    expect(find.text('点评'), findsWidgets);
    expect(find.text('用户'), findsWidgets);
    expect(find.text('我的'), findsWidgets);
    expect(find.text('布置'), findsOneWidget);
    expect(find.textContaining('进行中'), findsWidgets);
    expect(find.textContaining('已完成'), findsWidgets);
    expect(find.textContaining('待点评'), findsWidgets);
    expect(
      hasFinder(find.text(seedHomeworkTitle)) ||
          hasFinder(find.text(seedHomeworkTitle2)),
      isTrue,
    );

    await tester.tap(find.textContaining('已完成 ').hitTestable().last);
    await pumpUntil(tester, find.text('已完成批次'));
    await tester.tap(find.textContaining('进行中 ').hitTestable().last);
    await pumpUntil(tester, find.text('进行中批次'));
  });

  testWidgets('老师可打开布置作业并选择词集、学生和练习模式', (tester) async {
    await loginAsTeacher(tester);
    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, find.text('布置作业'));
    expect(find.text('选择词集'), findsOneWidget);
    expect(find.text('选择学生'), findsOneWidget);
    expect(find.text('练习模式'), findsOneWidget);
    await pumpUntil(tester, find.text('全选'));
    await pumpUntil(tester, find.text('清空'));
    await pumpUntil(
      tester,
      hasFinder(find.text('点此选择词集'))
          ? find.text('点此选择词集')
          : find.textContaining('词'),
    );
    if (hasFinder(find.text('点此选择词集'))) {
      await tester.tap(find.text('点此选择词集'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        hasFinder(find.text(seedTeacherWordSet)) ||
            hasFinder(find.text(seedBookTitle)) ||
            hasFinder(find.text('搜索')) ||
            hasFinder(find.byType(BottomSheet)),
        isTrue,
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
    }
    await pumpUntil(tester, find.textContaining(studentNickname));
    await tapVisible(tester, find.text('全选'));
    await tester.pump(const Duration(milliseconds: 200));
    await tapVisible(tester, find.text('清空'));
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  });

  testWidgets('老师可打开作业详情和学生进度', (tester) async {
    await loginAsTeacher(tester);
    final title = visibleSeedHomework();
    await tapVisible(tester, find.textContaining('词 ·'));
    await pumpUntilAny(tester, [
      find.text('学生进度'),
      find.text('完成率'),
      find.text(title),
    ]);
    expect(find.text(title), findsWidgets);
    expect(find.text('学生进度'), findsWidgets);
    expect(find.text(studentNickname), findsWidgets);
    expect(find.textContaining('全部模式'), findsWidgets);
    await tester.tap(find.byTooltip('删除'));
    await pumpUntil(tester, find.text('删除作业'));
    expect(find.textContaining('删除后不可恢复'), findsOneWidget);
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('删除作业'));
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  });

  testWidgets('老师可打开点评待办、历史和用户名册', (tester) async {
    await loginAsTeacher(tester);

    await openTab(tester, '点评');
    await pumpUntil(tester, find.text('按作业批次点评'));
    expect(find.textContaining('待办'), findsWidgets);
    expect(find.textContaining('待听录音'), findsWidgets);
    if (hasFinder(find.textContaining('历史'))) {
      await tapVisible(tester, find.textContaining('历史').first);
      await tester.pump(const Duration(milliseconds: 300));
    }
    if (hasFinder(find.text(seedHomeworkTitle)) ||
        hasFinder(find.text(seedHomeworkTitle2))) {
      final batch = hasFinder(find.text(seedHomeworkTitle))
          ? seedHomeworkTitle
          : seedHomeworkTitle2;
      await tapVisible(tester, find.text(batch));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        hasFinder(find.text('批次点评')) ||
            hasFinder(find.text(batch)) ||
            hasFinder(find.text(studentNickname)),
        isTrue,
      );
      await goBack(tester);
    }

    await openTab(tester, '用户');
    await pumpUntil(tester, find.text('搜索昵称 / 手机号'));
    await pumpUntil(tester, find.text(studentNickname));
    expect(find.textContaining('全员'), findsWidgets);
    expect(find.text('全部'), findsWidgets);
    expect(find.text('空闲'), findsWidgets);
    expect(find.text('离线'), findsWidgets);
    expect(find.text('全选学生'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '没有这个人xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await pumpUntil(tester, find.text('没有找到同学'));
    expect(find.text(studentNickname), findsNothing);

    await tester.enterText(find.byType(TextField).last, studentNickname);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await pumpUntil(tester, find.text(studentNickname));
    await tester.enterText(find.byType(TextField).last, '');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tapVisible(tester, find.text('离线'));
    await tester.pump(const Duration(milliseconds: 300));
    await tapVisible(tester, find.text('空闲'));
    await tester.pump(const Duration(milliseconds: 300));
    await tapVisible(tester, find.text('全部'));
    await pumpUntil(tester, find.text(studentNickname));

    await tester.tap(find.byTooltip('新建分组'));
    await pumpUntil(tester, find.text('新建分组'));
    await tester.tap(find.text('取消'));
    await pumpUntilGone(tester, find.text('新建分组'));

    await tester.tap(find.byTooltip('发放积分'));
    await pumpUntil(tester, find.textContaining('发积分'));
    expect(find.text('确认发放'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await pumpUntilGone(tester, find.text('确认发放'));

    await tapVisible(tester, find.text('全选学生'));
    await pumpUntil(tester, find.textContaining('已选'));
    expect(find.text('布置作业'), findsWidgets);
    await tapVisible(tester, find.text('布置作业'));
    await pumpUntil(tester, find.text('布置作业'));
    expect(find.text('选择词集'), findsOneWidget);
    await goBack(tester);
    await pumpUntil(tester, find.text('全选学生'));
    if (hasFinder(find.text('取消选择'))) {
      await tapVisible(tester, find.text('取消选择'));
      await pumpUntilGone(tester, find.text('取消选择'));
    }
  });

  testWidgets('老师我的页菜单都能打开', (tester) async {
    await loginAsTeacher(tester);
    await openTab(tester, '我的');
    await pumpUntil(tester, find.text(teacherNickname));
    expect(find.text('老师'), findsWidgets);

    await openMineMenu(tester, '词集管理');
    await pumpUntil(
      tester,
      hasFinder(find.text(seedTeacherWordSet))
          ? find.text(seedTeacherWordSet)
          : find.text('新建词集'),
    );
    expect(find.text('新建词集'), findsOneWidget);
    await tapVisible(tester, find.text('新建词集'));
    await pumpUntil(tester, find.text('词集名称'));
    await tester.tapAt(const Offset(8, 8));
    await tester.pump();
    await pumpUntilGone(tester, find.text('词集名称'));

    if (hasFinder(find.text(seedTeacherWordSet))) {
      await tapVisible(tester, find.text(seedTeacherWordSet));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        hasFinder(find.text('加词')) ||
            hasFinder(find.textContaining('词 ·')) ||
            hasFinder(find.text(seedTeacherWordSet)),
        isTrue,
      );
      await tapVisible(tester, find.text('加词'));
      await pumpUntil(tester, find.text('选择单词'));
      await tester.tap(find.text('取消'));
      await pumpUntilGone(tester, find.text('选择单词'));
      await tester.tap(find.byType(PopupMenuButton<String>));
      await pumpUntil(tester, find.text('重命名'));
      await tester.tap(find.text('重命名'));
      await pumpUntil(tester, find.text('修改词集名称'));
      await tester.tapAt(const Offset(8, 8));
      await pumpUntilGone(tester, find.text('修改词集名称'));
      await goBack(tester);
      await pumpUntil(tester, find.text('新建词集'));
    }
    await goBack(tester);
    await pumpUntil(tester, find.text('词集管理'));

    await openMineMenu(tester, '积分记录');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('学生手机号'), findsOneWidget);
    expect(find.text('搜索学生或事由'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '没有这条记录xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await goBack(tester);
    await pumpUntil(tester, find.text('词集管理'));

    await openMineMenu(tester, '意见反馈');
    await pumpUntil(tester, find.text('提交反馈'));
    await goBack(tester);
    await pumpUntil(tester, find.text('词集管理'));

    await openMineMenu(tester, '设置');
    expect(find.text('修改密码'), findsOneWidget);
    expect(find.text('游戏声音'), findsNothing);
    expect(find.text('用户协议'), findsOneWidget);
    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.text('清理缓存'), findsOneWidget);
    expect(find.text('注销账号'), findsOneWidget);
    await tapVisible(tester, find.text('修改密码'));
    await pumpUntil(tester, find.text('原密码'));
    await tester.tap(find.text('取消'));
    await pumpUntilGone(tester, find.text('原密码'));

    await tapVisible(tester, find.text('用户协议'));
    await tester.pump(const Duration(milliseconds: 400));
    expectPluginSafePage(tester, '用户协议');
    await goBack(tester);
    await pumpUntilHit(tester, find.text('修改密码'));

    await tapVisible(tester, find.text('隐私政策'));
    await tester.pump(const Duration(milliseconds: 400));
    expectPluginSafePage(tester, '隐私政策');
    await goBack(tester);
    await pumpUntilHit(tester, find.text('修改密码'));

    await tapVisible(tester, find.text('清理缓存'));
    await pumpUntil(tester, find.text('确认清理'));
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('确认清理'));

    await tapVisible(tester, find.text('注销账号'));
    await pumpUntil(tester, find.text('确认注销'));
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('确认注销'));

    await goBack(tester);
    await pumpUntil(tester, find.text('词集管理'));
  });

  testWidgets('老师退出登录回到登录页', (tester) async {
    await loginAsTeacher(tester);
    await logoutFromMine(tester);
    expect(find.text('开始学习'), findsOneWidget);
  });
}
